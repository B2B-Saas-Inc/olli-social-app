import { useState, useCallback, useRef } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { avatarApi } from '@/api/avatar'
import { useWorkspace } from './useWorkspace'
import toast from 'react-hot-toast'
import type { AvatarMessage, AvatarChatResponse } from '@/types'

/**
 * Primary hook for avatar chat functionality.
 * Supports both REST-based chat (original) and SSE streaming with audio playback.
 */
export function useAvatarChat() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [messages, setMessages] = useState<AvatarMessage[]>([])
  const [conversationId, setConversationId] = useState<string | null>(null)

  const chatMutation = useMutation({
    mutationFn: (data: { message: string; conversation_id?: string }) =>
      avatarApi.chat(workspaceId, data),
    onSuccess: (response: AvatarChatResponse) => {
      // Update conversation ID if it's a new conversation
      if (response.conversation_id && response.conversation_id !== conversationId) {
        setConversationId(response.conversation_id)
      }

      // Add assistant message
      const assistantMessage: AvatarMessage = {
        id: `msg-${Date.now()}`,
        role: 'assistant',
        content: response.content,
        created_at: new Date().toISOString(),
      }
      setMessages((prev) => [...prev, assistantMessage])

      // Add tool messages for executed actions
      if (response.executed_actions && response.executed_actions.length > 0) {
        const toolMessages: AvatarMessage[] = response.executed_actions.map((action, idx) => ({
          id: `tool-${Date.now()}-${idx}`,
          role: 'tool' as const,
          content: action.success
            ? `Successfully executed: ${action.action}`
            : `Failed: ${action.action} - ${action.error || 'Unknown error'}`,
          tool_name: action.action,
          tool_result: action,
          created_at: new Date().toISOString(),
        }))
        setMessages((prev) => [...prev, ...toolMessages])
      }

      // Invalidate conversations list
      queryClient.invalidateQueries({ queryKey: ['avatar-conversations', workspaceId] })
    },
    onError: () => {
      toast.error('Failed to get a response from Olli')
    },
  })

  const sendMessage = useCallback(
    (text: string) => {
      // Add user message immediately
      const userMessage: AvatarMessage = {
        id: `user-${Date.now()}`,
        role: 'user',
        content: text,
        created_at: new Date().toISOString(),
      }
      setMessages((prev) => [...prev, userMessage])

      // Send to API
      chatMutation.mutate({
        message: text,
        conversation_id: conversationId || undefined,
      })
    },
    [conversationId, chatMutation]
  )

  const startNewConversation = useCallback(() => {
    setMessages([])
    setConversationId(null)
  }, [])

  const loadConversation = useCallback(
    async (convId: string) => {
      try {
        const data = await avatarApi.getConversation(workspaceId, convId)
        setConversationId(convId)
        setMessages(data.messages)
      } catch {
        toast.error('Failed to load conversation')
      }
    },
    [workspaceId]
  )

  return {
    messages,
    conversationId,
    sendMessage,
    isLoading: chatMutation.isPending,
    error: chatMutation.error,
    startNewConversation,
    loadConversation,
  }
}

/**
 * Hook for SSE-based streaming avatar chat with audio playback support.
 * Connects to the chat_stream endpoint and handles token streaming,
 * tool events, and audio_chunk events from the ElevenLabsVoiceExtension.
 *
 * Audio playback:
 *   - Decodes base64 audio from audio_chunk SSE events
 *   - Creates a Blob URL and plays via the Web Audio API
 *   - Handles browser autoplay restrictions gracefully
 *   - Cleans up Blob URLs after playback to prevent memory leaks
 */
export function useAvatarChatStream() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [messages, setMessages] = useState<AvatarMessage[]>([])
  const [conversationId, setConversationId] = useState<string | null>(null)
  const [isStreaming, setIsStreaming] = useState(false)
  const [streamingContent, setStreamingContent] = useState('')
  const abortControllerRef = useRef<AbortController | null>(null)

  /**
   * Handles audio_chunk SSE events by decoding base64 audio,
   * creating a playable Blob URL, and initiating playback.
   * Catches autoplay blocks gracefully (common on mobile browsers).
   */
  const handleAudioChunk = useCallback((event: { audio_base64?: string; mime_type?: string }) => {
    if (!event.audio_base64) return

    try {
      // Decode base64 audio data to binary
      const audioBytes = atob(event.audio_base64)
      const audioBuffer = new Uint8Array(audioBytes.length)
      for (let i = 0; i < audioBytes.length; i++) {
        audioBuffer[i] = audioBytes.charCodeAt(i)
      }

      // Create a Blob and object URL for playback
      const blob = new Blob([audioBuffer], { type: event.mime_type || 'audio/mpeg' })
      const url = URL.createObjectURL(blob)
      const audio = new Audio(url)

      // Attempt playback — may be blocked by browser autoplay policy
      audio.play().catch((e) => console.warn('Audio autoplay blocked:', e))

      // Clean up the Blob URL after playback completes to prevent memory leaks
      audio.onended = () => URL.revokeObjectURL(url)
      audio.onerror = () => URL.revokeObjectURL(url)
    } catch (e) {
      console.warn('Failed to play audio chunk:', e)
    }
  }, [])

  /**
   * Sends a message via the SSE streaming endpoint.
   * Parses SSE events and routes them to appropriate handlers:
   *   - token: appends to streaming content
   *   - audio_chunk: triggers audio playback
   *   - tool_start/tool_end: logs tool execution
   *   - done: finalizes the message
   *   - error: displays error toast
   */
  const sendMessageStream = useCallback(
    async (text: string) => {
      // Add user message immediately for instant feedback
      const userMessage: AvatarMessage = {
        id: `user-${Date.now()}`,
        role: 'user',
        content: text,
        created_at: new Date().toISOString(),
      }
      setMessages((prev) => [...prev, userMessage])
      setIsStreaming(true)
      setStreamingContent('')

      // Create abort controller for cancellation support
      const abortController = new AbortController()
      abortControllerRef.current = abortController

      try {
        const url = `/api/v1/workspaces/${workspaceId}/ai/avatar/chat_stream?message=${encodeURIComponent(text)}${conversationId ? `&conversation_id=${conversationId}` : ''}`

        const response = await fetch(url, {
          headers: {
            'Authorization': `Bearer ${localStorage.getItem('auth_token')}`,
          },
          signal: abortController.signal,
        })

        if (!response.ok) {
          throw new Error(`Stream request failed: ${response.status}`)
        }

        const reader = response.body?.getReader()
        if (!reader) throw new Error('No response body')

        const decoder = new TextDecoder()
        let buffer = ''
        let fullContent = ''

        // Read the SSE stream chunk by chunk
        while (true) {
          const { done, value } = await reader.read()
          if (done) break

          buffer += decoder.decode(value, { stream: true })

          // Parse SSE events from the buffer (events are separated by double newlines)
          const events = buffer.split('\n\n')
          buffer = events.pop() || '' // Keep incomplete event in buffer

          for (const eventStr of events) {
            if (!eventStr.trim()) continue

            // Parse SSE event format: "event: <type>\ndata: <json>"
            const eventMatch = eventStr.match(/event: (\w+)\ndata: (.+)/s)
            if (!eventMatch) continue

            const [, eventType, dataStr] = eventMatch
            let eventData: Record<string, unknown>

            try {
              eventData = JSON.parse(dataStr)
            } catch {
              continue
            }

            // Route events to appropriate handlers
            switch (eventType) {
              case 'token': {
                // Append incremental token to streaming content
                const content = (eventData.content as string) || ''
                fullContent += content
                setStreamingContent(fullContent)
                break
              }

              case 'audio_chunk': {
                // Play audio from ElevenLabs voice synthesis
                handleAudioChunk(eventData as { audio_base64?: string; mime_type?: string })
                break
              }

              case 'tool_start': {
                // Tool execution started — could add UI indicator here
                console.debug('[Avatar] Tool started:', eventData.tool)
                break
              }

              case 'tool_end': {
                // Tool execution completed
                console.debug('[Avatar] Tool completed:', eventData.tool)
                break
              }

              case 'done': {
                // Agent finished — finalize the assistant message
                const doneContent = (eventData.content as string) || fullContent
                const assistantMessage: AvatarMessage = {
                  id: `msg-${Date.now()}`,
                  role: 'assistant',
                  content: doneContent,
                  created_at: new Date().toISOString(),
                }
                setMessages((prev) => [...prev, assistantMessage])
                setStreamingContent('')
                break
              }

              case 'error': {
                toast.error((eventData.message as string) || 'An error occurred')
                break
              }
            }
          }
        }
      } catch (e) {
        if ((e as Error).name !== 'AbortError') {
          console.error('Stream error:', e)
          toast.error('Failed to get a streaming response from Olli')
        }
      } finally {
        setIsStreaming(false)
        abortControllerRef.current = null
        // Refresh conversations list after stream completes
        queryClient.invalidateQueries({ queryKey: ['avatar-conversations', workspaceId] })
      }
    },
    [workspaceId, conversationId, handleAudioChunk, queryClient]
  )

  /** Cancel an active stream */
  const cancelStream = useCallback(() => {
    abortControllerRef.current?.abort()
  }, [])

  const startNewConversation = useCallback(() => {
    setMessages([])
    setConversationId(null)
    setStreamingContent('')
  }, [])

  const loadConversation = useCallback(
    async (convId: string) => {
      try {
        const data = await avatarApi.getConversation(workspaceId, convId)
        setConversationId(convId)
        setMessages(data.messages)
      } catch {
        toast.error('Failed to load conversation')
      }
    },
    [workspaceId]
  )

  return {
    messages,
    conversationId,
    sendMessage: sendMessageStream,
    isLoading: isStreaming,
    isStreaming,
    streamingContent,
    cancelStream,
    error: null,
    startNewConversation,
    loadConversation,
  }
}

export function useAvatarConversations() {
  const { workspaceId } = useWorkspace()

  return useQuery({
    queryKey: ['avatar-conversations', workspaceId],
    queryFn: () => avatarApi.listConversations(workspaceId),
    enabled: !!workspaceId,
  })
}

export function useDeleteAvatarConversation() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (conversationId: string) =>
      avatarApi.deleteConversation(workspaceId, conversationId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['avatar-conversations', workspaceId] })
      toast.success('Conversation deleted')
    },
    onError: () => {
      toast.error('Failed to delete conversation')
    },
  })
}
