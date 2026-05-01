/**
 * useAvatarChatStream — React hook for SSE-based streaming avatar chat.
 *
 * Connects to the GET /api/v1/workspaces/:id/ai/avatar/chat_stream endpoint
 * using fetch + ReadableStream to receive Server-Sent Events. Handles ruby-pi
 * v0.1.5 event payloads:
 *   - text_delta        — incremental content tokens appended to the current message
 *   - tool_start        — a tool invocation has begun (updates tool execution state)
 *   - tool_end          — a tool invocation has completed (success or failure)
 *   - provider_fallback — fallback provider restarted streaming; clear partial text
 *   - compaction        — long context was summarized
 *   - done              — the final complete response (UI finalizes here)
 *   - audio_chunk       — optional ElevenLabs TTS audio, emitted AFTER done so
 *                         TTS latency does not stall message finalization
 *   - error             — an error occurred during generation
 *
 * Falls back to the existing synchronous POST /chat endpoint when:
 *   - The streaming endpoint returns 404 (feature flag disabled)
 *   - A network error prevents the SSE connection
 *
 * @example
 *   const { messages, sendMessage, isStreaming } = useAvatarChatStream()
 *   sendMessage("Create a LinkedIn post about AI trends")
 */

import { useState, useCallback, useRef } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { avatarApi } from '@/api/avatar'
import { useWorkspace } from './useWorkspace'
import toast from 'react-hot-toast'
import type { AvatarMessage } from '@/types'

/** SSE event payload types emitted by the streaming endpoint. */
interface SSETextDelta {
  type: 'text_delta'
  content: string
}

interface SSEToolStart {
  type: 'tool_start'
  tool: string
  arguments?: Record<string, unknown>
}

interface SSEToolEnd {
  type: 'tool_end'
  tool: string
  success: boolean
  result?: Record<string, unknown>
  duration_ms?: number
}

interface SSEProviderFallback {
  type: 'provider_fallback'
  failed_provider?: string
  fallback_provider?: string
}

interface SSECompaction {
  type: 'compaction'
  dropped_count?: number
}

interface SSEAudioChunk {
  type: 'audio_chunk'
  audio_base64: string
  mime_type?: string
}

interface SSEDone {
  type: 'done'
  content: string
  conversation_id: string
}

interface SSEError {
  type: 'error'
  message: string
}

type SSEEvent =
  | SSETextDelta
  | SSEToolStart
  | SSEToolEnd
  | SSEProviderFallback
  | SSECompaction
  | SSEAudioChunk
  | SSEDone
  | SSEError

/** State for a tool that is currently executing or has finished. */
interface ToolExecution {
  name: string
  status: 'running' | 'success' | 'failed'
}

/** Return type for the useAvatarChatStream hook. */
interface UseAvatarChatStreamReturn {
  /** All messages in the current conversation (user + assistant + tool). */
  messages: AvatarMessage[]
  /** The active conversation UUID, or null for a new conversation. */
  conversationId: string | null
  /** Send a message — uses streaming if available, falls back to sync. */
  sendMessage: (text: string) => void
  /** True while the agent is generating a streaming response. */
  isStreaming: boolean
  /** True while a synchronous (fallback) request is in flight. */
  isLoading: boolean
  /** Tools currently executing or recently completed during this turn. */
  activeTools: ToolExecution[]
  /** Start a fresh conversation (clears messages and conversation ID). */
  startNewConversation: () => void
  /** Load an existing conversation's history from the API. */
  loadConversation: (conversationId: string) => Promise<void>
}

/**
 * Resolves the base URL for API requests by reading the Vite environment
 * variable, stripping any trailing slash.
 */
function getApiBaseUrl(): string {
  const base = import.meta.env.VITE_API_URL || 'http://localhost:3000/v1'
  return base.endsWith('/') ? base.slice(0, -1) : base
}

/**
 * Retrieves the current auth token from localStorage. The token key matches
 * the convention used by the existing apiClient (axios instance).
 */
function getAuthToken(): string | null {
  return localStorage.getItem('olli_jwt')
}

function playAudioChunk(event: SSEAudioChunk): void {
  if (!event.audio_base64) return

  try {
    const audioBytes = atob(event.audio_base64)
    const audioBuffer = new Uint8Array(audioBytes.length)
    for (let i = 0; i < audioBytes.length; i += 1) {
      audioBuffer[i] = audioBytes.charCodeAt(i)
    }

    const blob = new Blob([audioBuffer], { type: event.mime_type || 'audio/mpeg' })
    const url = URL.createObjectURL(blob)
    const audio = new Audio(url)

    audio.play().catch((error) => {
      console.warn('[useAvatarChatStream] Audio autoplay blocked:', error)
    })
    audio.onended = () => URL.revokeObjectURL(url)
    audio.onerror = () => URL.revokeObjectURL(url)
  } catch (error) {
    console.warn('[useAvatarChatStream] Failed to play audio chunk:', error)
  }
}


export function useAvatarChatStream(): UseAvatarChatStreamReturn {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  // Conversation state
  const [messages, setMessages] = useState<AvatarMessage[]>([])
  const [conversationId, setConversationId] = useState<string | null>(null)
  const [isStreaming, setIsStreaming] = useState(false)
  const [isLoading, setIsLoading] = useState(false)
  const [activeTools, setActiveTools] = useState<ToolExecution[]>([])

  // AbortController ref for cancelling in-flight streams
  const abortRef = useRef<AbortController | null>(null)

  /**
   * Processes a single parsed SSE event, updating message and tool state.
   *
   * @param event - The parsed SSE event object
   * @param streamingMessageId - The ID of the assistant message being built
   */
  const handleSSEEvent = useCallback(
    (event: SSEEvent, streamingMessageId: string) => {
      switch (event.type) {
        case 'text_delta':
          // Append incremental content to the streaming assistant message
          setMessages((prev) =>
            prev.map((msg) =>
              msg.id === streamingMessageId
                ? { ...msg, content: msg.content + event.content }
                : msg
            )
          )
          break

        case 'tool_start':
          // Track the tool as currently running
          setActiveTools((prev) => [
            ...prev,
            { name: event.tool, status: 'running' },
          ])
          break

        case 'tool_end':
          // Update the tool's status to success or failed
          setActiveTools((prev) =>
            prev.map((t) =>
              t.name === event.tool
                ? { ...t, status: event.success ? 'success' : 'failed' }
                : t
            )
          )
          break

        case 'provider_fallback':
          // ruby-pi restarts generation on the fallback provider. Clear any
          // partial text emitted by the failed primary before continuing.
          setMessages((prev) =>
            prev.map((msg) =>
              msg.id === streamingMessageId
                ? { ...msg, content: '' }
                : msg
            )
          )
          break

        case 'compaction':
          // Informational only; ruby-pi owns compaction and summary role selection.
          console.debug('[Avatar] Context compacted:', event.dropped_count)
          break

        case 'audio_chunk':
          // Audio arrives AFTER the 'done' event so TTS latency does not
          // stall message finalization. Playback is fire-and-forget.
          playAudioChunk(event)
          break

        case 'done':
          // Replace the streaming message content with the final complete content
          setMessages((prev) =>
            prev.map((msg) =>
              msg.id === streamingMessageId
                ? { ...msg, content: event.content }
                : msg
            )
          )
          // Update conversation ID if the backend assigned one (new conversation)
          if (event.conversation_id) {
            setConversationId(event.conversation_id)
          }
          break

        case 'error':
          // Show error notification to the user
          toast.error(`Olli error: ${event.message}`)
          break
      }
    },
    []
  )

  /**
   * Attempts to send a message via the SSE streaming endpoint. Returns true
   * if streaming succeeded, false if the endpoint is unavailable (404) and
   * the caller should fall back to the synchronous endpoint.
   *
   * @param text - The user's message text
   * @param streamingMsgId - The pre-allocated assistant message ID
   * @returns True if streaming was used, false to trigger fallback
   */
  const tryStreamingChat = useCallback(
    async (text: string, streamingMsgId: string): Promise<boolean> => {
      const baseUrl = getApiBaseUrl()
      const token = getAuthToken()

      // Build the streaming endpoint URL with query parameters
      const streamUrl = new URL(
        `${baseUrl}/workspaces/${workspaceId}/ai/avatar/chat_stream`
      )
      streamUrl.searchParams.set('message', text)
      if (conversationId) {
        streamUrl.searchParams.set('conversation_id', conversationId)
      }

      // Create an AbortController so the stream can be cancelled
      const controller = new AbortController()
      abortRef.current = controller

      try {
        const response = await fetch(streamUrl.toString(), {
          method: 'GET',
          headers: {
            Accept: 'text/event-stream',
            ...(token ? { Authorization: `Bearer ${token}` } : {}),
          },
          signal: controller.signal,
        })

        // If the endpoint returns 404, streaming is disabled — fall back
        if (response.status === 404) {
          return false
        }

        // If the response is not OK for other reasons, throw
        if (!response.ok) {
          throw new Error(`Stream request failed: ${response.status}`)
        }

        // Read the SSE stream via ReadableStream
        const reader = response.body?.getReader()
        if (!reader) {
          return false
        }

        const decoder = new TextDecoder()
        let buffer = ''

        setIsStreaming(true)

        // Process chunks from the ReadableStream
        while (true) {
          const { done, value } = await reader.read()
          if (done) break

          // Decode the chunk and append to the buffer
          buffer += decoder.decode(value, { stream: true })

          // Parse complete SSE events from the buffer (delimited by \n\n)
          const events = buffer.split('\n\n')
          // Keep the last incomplete chunk in the buffer
          buffer = events.pop() || ''

          for (const eventStr of events) {
            // SSE events are prefixed with "data: "
            const dataLine = eventStr
              .split('\n')
              .find((line) => line.startsWith('data: '))

            if (dataLine) {
              try {
                const data: SSEEvent = JSON.parse(dataLine.slice(6))
                handleSSEEvent(data, streamingMsgId)
              } catch {
                // Skip malformed JSON events
                console.warn('[useAvatarChatStream] Failed to parse SSE event:', dataLine)
              }
            }
          }
        }

        return true
      } catch (error) {
        // AbortError means we cancelled intentionally — not a real error
        if (error instanceof DOMException && error.name === 'AbortError') {
          return true
        }
        // Network errors or other failures — signal fallback
        console.warn('[useAvatarChatStream] Streaming failed, falling back:', error)
        return false
      } finally {
        setIsStreaming(false)
        abortRef.current = null
      }
    },
    [workspaceId, conversationId, handleSSEEvent]
  )

  /**
   * Falls back to the synchronous POST /chat endpoint when streaming is
   * unavailable. Updates the assistant message in-place with the full response.
   *
   * @param text - The user's message text
   * @param streamingMsgId - The pre-allocated assistant message ID
   */
  const fallbackSyncChat = useCallback(
    async (text: string, streamingMsgId: string) => {
      setIsLoading(true)
      try {
        const response = await avatarApi.chat(workspaceId, {
          message: text,
          conversation_id: conversationId || undefined,
        })

        // Update the placeholder assistant message with the full response
        setMessages((prev) =>
          prev.map((msg) =>
            msg.id === streamingMsgId
              ? { ...msg, content: response.content }
              : msg
          )
        )

        // Update conversation ID from the response
        if (response.conversation_id) {
          setConversationId(response.conversation_id)
        }
      } catch {
        // Remove the placeholder message on failure
        setMessages((prev) => prev.filter((msg) => msg.id !== streamingMsgId))
        toast.error('Failed to get a response from Olli')
      } finally {
        setIsLoading(false)
      }
    },
    [workspaceId, conversationId]
  )

  /**
   * Sends a message to the Olli avatar. Attempts SSE streaming first, and
   * falls back to the synchronous endpoint if streaming is unavailable.
   *
   * @param text - The user's message text
   */
  const sendMessage = useCallback(
    async (text: string) => {
      // Immediately add the user's message to the conversation
      const userMessage: AvatarMessage = {
        id: `user-${Date.now()}`,
        role: 'user',
        content: text,
        created_at: new Date().toISOString(),
      }

      // Pre-allocate an empty assistant message for streaming to populate
      const streamingMsgId = `assistant-${Date.now()}`
      const assistantPlaceholder: AvatarMessage = {
        id: streamingMsgId,
        role: 'assistant',
        content: '',
        created_at: new Date().toISOString(),
      }

      setMessages((prev) => [...prev, userMessage, assistantPlaceholder])
      setActiveTools([])

      // Attempt streaming, fall back to synchronous if unavailable
      const streamingUsed = await tryStreamingChat(text, streamingMsgId)
      if (!streamingUsed) {
        await fallbackSyncChat(text, streamingMsgId)
      }

      // Invalidate conversations list to reflect updates
      queryClient.invalidateQueries({
        queryKey: ['avatar-conversations', workspaceId],
      })
    },
    [tryStreamingChat, fallbackSyncChat, queryClient, workspaceId]
  )

  /**
   * Resets the conversation state — clears all messages, the conversation ID,
   * and any active tool executions.
   */
  const startNewConversation = useCallback(() => {
    // Cancel any in-flight stream
    if (abortRef.current) {
      abortRef.current.abort()
    }
    setMessages([])
    setConversationId(null)
    setActiveTools([])
  }, [])

  /**
   * Loads an existing conversation's message history from the API and sets
   * it as the active conversation.
   *
   * @param convId - The UUID of the conversation to load
   */
  const loadConversation = useCallback(
    async (convId: string) => {
      try {
        const data = await avatarApi.getConversation(workspaceId, convId)
        setConversationId(convId)
        setMessages(data.messages)
        setActiveTools([])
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
    isStreaming,
    isLoading,
    activeTools,
    startNewConversation,
    loadConversation,
  }
}
