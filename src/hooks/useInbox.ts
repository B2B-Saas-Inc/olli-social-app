import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { inboxApi } from '@/api/inbox'
import { useWorkspace } from './useWorkspace'
import toast from 'react-hot-toast'

export function useConversations() {
  const { workspaceId } = useWorkspace()

  return useQuery({
    queryKey: ['conversations', workspaceId],
    queryFn: () => inboxApi.listConversations(workspaceId),
    enabled: !!workspaceId,
    retry: 1,
    refetchInterval: (query) => query.state.error ? false : 30000,
  })
}

export function useConversation(conversationId: string | null) {
  const { workspaceId } = useWorkspace()

  return useQuery({
    queryKey: ['conversation', workspaceId, conversationId],
    queryFn: () => inboxApi.getConversation(workspaceId, conversationId!),
    enabled: !!workspaceId && !!conversationId,
    refetchInterval: 15000,
  })
}

export function useReplyToConversation() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: ({ conversationId, message }: { conversationId: string; message: string }) =>
      inboxApi.replyToConversation(workspaceId, conversationId, message),
    onSuccess: (_data, variables) => {
      queryClient.invalidateQueries({
        queryKey: ['conversation', workspaceId, variables.conversationId],
      })
      queryClient.invalidateQueries({ queryKey: ['conversations', workspaceId] })
      toast.success('Message sent')
    },
    onError: () => {
      toast.error('Failed to send message')
    },
  })
}

export function useCreateConversation() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: { recipient_linkedin_id: string; message: string }) =>
      inboxApi.createConversation(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['conversations', workspaceId] })
      toast.success('Conversation started')
    },
    onError: () => {
      toast.error('Failed to start conversation')
    },
  })
}
