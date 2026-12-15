import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import {
  amplificationApi,
  type AmplificationKind,
  type AmplificationPost,
  type CreateAmplificationPostInput,
} from '@/api/amplification'
import { anyInFlight } from '@/lib/amplification'
import { apiErrorMessage as errorMessage } from '@/utils/apiError'

// While a one-click action waits for its network, check again every few
// seconds; stop once every action is confirmed or failed.
const IN_FLIGHT_POLL_MS = 4000

export function useAmplificationPosts(workspaceId: string, filter?: 'all' | 'mine' | 'joined') {
  return useQuery({
    queryKey: ['amplification_posts', workspaceId, filter],
    queryFn: () => amplificationApi.list(workspaceId, filter),
    enabled: !!workspaceId,
    refetchInterval: (query) => (anyInFlight(query.state.data) ? IN_FLIGHT_POLL_MS : false),
  })
}

export function useAmplificationPost(workspaceId: string, postId: string) {
  return useQuery({
    queryKey: ['amplification_posts', workspaceId, postId],
    queryFn: () => amplificationApi.get(workspaceId, postId),
    enabled: !!workspaceId && !!postId,
    retry: false,
    refetchInterval: (query) =>
      anyInFlight(query.state.data ? [query.state.data as AmplificationPost] : []) ? IN_FLIGHT_POLL_MS : false,
  })
}

export function useAmplificationAction(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (input: { postId: string; platform: string; kind: AmplificationKind; body?: string }) =>
      amplificationApi.act(workspaceId, input.postId, { platform: input.platform, kind: input.kind, body: input.body }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['amplification_posts', workspaceId] })
    },
    onError: (error) => {
      toast.error(errorMessage(error, 'Olli could not send that. Nothing was posted.'))
      queryClient.invalidateQueries({ queryKey: ['amplification_posts', workspaceId] })
    },
  })
}

export function useSelfReportAmplification(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (input: { postId: string; platform: string }) =>
      amplificationApi.selfReport(workspaceId, input.postId, input.platform),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['amplification_posts', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['point-balance', workspaceId] })
      toast.success('Recorded as self-reported')
    },
    onError: (error) => {
      toast.error(errorMessage(error, 'Could not record that share'))
    },
  })
}

export function useSuggestAmplificationComment(workspaceId: string) {
  return useMutation({
    mutationFn: (input: { postId: string; platform: string }) =>
      amplificationApi.suggestComment(workspaceId, input.postId, input.platform),
    onError: (error) => {
      toast.error(errorMessage(error, 'No suggestion right now. Write your own comment.'))
    },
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
