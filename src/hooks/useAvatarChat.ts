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
