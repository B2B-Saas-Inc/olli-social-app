import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { bioPagesApi } from '@/api/bioPages'
import type { BioItemInput, BioPage, BioPageEnvelope, BioPageInput } from '@/lib/bioPages'
import { apiErrorMessage } from '@/utils/apiError'

const keys = {
  page: (workspaceId: string) => ['bio-page', workspaceId] as const,
  profiles: (workspaceId: string) => ['bio-profiles', workspaceId] as const,
  analytics: (workspaceId: string, days: number) => ['bio-analytics', workspaceId, days] as const,
  signups: (workspaceId: string, page: number) => ['bio-signups', workspaceId, page] as const,
}

export function useBioPage(workspaceId: string) {
  return useQuery({
    queryKey: keys.page(workspaceId),
    queryFn: () => bioPagesApi.get(workspaceId),
    enabled: !!workspaceId,
  })
}

/** The member's connected accounts, as profile addresses for the page. */
export function useBioProfiles(workspaceId: string, enabled: boolean) {
  return useQuery({
    queryKey: keys.profiles(workspaceId),
    queryFn: () => bioPagesApi.profiles(workspaceId),
    enabled: !!workspaceId && enabled,
  })
}

export function useBioAnalytics(workspaceId: string, days: number, enabled: boolean) {
  return useQuery({
    queryKey: keys.analytics(workspaceId, days),
    queryFn: () => bioPagesApi.analytics(workspaceId, days),
    enabled: !!workspaceId && enabled,
  })
}

/** One page of the people who signed up. Only admins may see it. */
export function useBioSignups(workspaceId: string, page: number, enabled: boolean) {
  return useQuery({
    queryKey: keys.signups(workspaceId, page),
    queryFn: () => bioPagesApi.signups(workspaceId, page),
    enabled: !!workspaceId && enabled,
    placeholderData: (previous) => previous,
  })
}

export function useRemoveBioSignup(workspaceId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (id: string) => bioPagesApi.removeSignup(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['bio-signups', workspaceId] })
      queryClient.invalidateQueries({ queryKey: keys.page(workspaceId) })
      toast.success('Removed from the list.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'That was not removed.')),
  })
}

export function useResendBioSignup(workspaceId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (id: string) => bioPagesApi.resendSignup(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['bio-signups', workspaceId] })
      toast.success('Sending it again.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'It was not sent.')),
  })
}

export function useTestBioWebhook(workspaceId: string) {
  return useMutation({
    mutationFn: () => bioPagesApi.testWebhook(workspaceId),
    onSuccess: (result) => toast.success(`The address answered ${result.status}.`),
    onError: (error) => toast.error(apiErrorMessage(error, 'The test did not go through.')),
  })
}

/** Every change answers with the whole page, which replaces what is held. */
function usePageMutation<T>(workspaceId: string, run: (input: T) => Promise<BioPage>, failure: string, success?: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: run,
    onSuccess: (page) => {
      queryClient.setQueryData<BioPageEnvelope>(keys.page(workspaceId), (old) => (old ? { ...old, data: page, suggestion: null } : old))
      if (success) toast.success(success)
    },
    onError: (error) => toast.error(apiErrorMessage(error, failure)),
  })
}

export function useCreateBioPage(workspaceId: string) {
  return usePageMutation(workspaceId, (input: { handle: string; display_name?: string }) => bioPagesApi.create(workspaceId, input),
    'The page was not made.')
}

export function useUpdateBioPage(workspaceId: string, success?: string) {
  return usePageMutation(workspaceId, (input: BioPageInput) => bioPagesApi.update(workspaceId, input), 'The page was not saved.', success)
}

export function useAddBioItem(workspaceId: string) {
  return usePageMutation(workspaceId, (input: BioItemInput) => bioPagesApi.addItem(workspaceId, input), 'That was not added.')
}

export function useUpdateBioItem(workspaceId: string) {
  return usePageMutation(workspaceId, ({ id, input }: { id: string; input: BioItemInput }) => bioPagesApi.updateItem(workspaceId, id, input),
    'That was not saved.')
}

export function useRemoveBioItem(workspaceId: string) {
  return usePageMutation(workspaceId, (id: string) => bioPagesApi.removeItem(workspaceId, id), 'That was not removed.')
}

export function useReorderBioItems(workspaceId: string) {
  return usePageMutation(workspaceId, (ids: string[]) => bioPagesApi.reorder(workspaceId, ids), 'The order was not saved.')
}
