import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { amplificationApi, type CreateAmplificationPostInput } from '@/api/amplification'

export function useAmplificationPosts(workspaceId: string, filter?: 'all' | 'mine' | 'joined') {
  return useQuery({
    queryKey: ['amplification_posts', workspaceId, filter],
    queryFn: () => amplificationApi.list(workspaceId, filter),
    enabled: !!workspaceId,
  })
}

export function useAmplificationPost(workspaceId: string, postId: string) {
  return useQuery({
    queryKey: ['amplification_posts', workspaceId, postId],
    queryFn: () => amplificationApi.get(workspaceId, postId),
    enabled: !!workspaceId && !!postId,
    retry: false,
  })
}

export function useCreateAmplificationPost(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: CreateAmplificationPostInput) =>
      amplificationApi.create(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['amplification_posts', workspaceId] })
      toast.success('Post submitted for amplification')
    },
    onError: () => {
      toast.error('Failed to submit post for amplification')
    },
  })
}

export function useDeleteAmplificationPost(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (postId: string) => amplificationApi.destroy(workspaceId, postId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['amplification_posts', workspaceId] })
      toast.success('Amplification post removed')
    },
    onError: () => {
      toast.error('Failed to remove amplification post')
    },
  })
}

export function useJoinAmplification(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (postId: string) => amplificationApi.join(workspaceId, postId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['amplification_posts', workspaceId] })
      toast.success('You joined the amplification!')
    },
    onError: () => {
      toast.error('Failed to join amplification')
    },
  })
}

export function useLeaveAmplification(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: ({ postId, participantId }: { postId: string; participantId: string }) =>
      amplificationApi.leave(workspaceId, postId, participantId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['amplification_posts', workspaceId] })
      toast.success('You left the amplification')
    },
    onError: () => {
      toast.error('Failed to leave amplification')
    },
  })
}
