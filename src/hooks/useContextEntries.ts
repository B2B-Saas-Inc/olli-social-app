import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useWorkspace } from './useWorkspace'
import { contextEntriesApi } from '@/api/contextEntries'
import type { ContextEntryInput } from '@/api/contextEntries'

const key = (workspaceId: string) => ['context-entries', workspaceId]

export function useContextEntries(status: 'active' | 'proposed', enabled = true) {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: [...key(workspaceId), status],
    queryFn: () => contextEntriesApi.list(workspaceId, status),
    enabled: !!workspaceId && enabled,
  })
}

/** Every change to an entry can change both lists, so each one refreshes both. */
function useEntryMutation<T>(fn: (workspaceId: string, input: T) => Promise<unknown>) {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (input: T) => fn(workspaceId, input),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: key(workspaceId) }),
  })
}

export const useAddContextEntry = () =>
  useEntryMutation((ws, data: ContextEntryInput) => contextEntriesApi.create(ws, data))

export const useReviseContextEntry = () =>
  useEntryMutation((ws, { id, ...data }: { id: string; title?: string; body: string }) =>
    contextEntriesApi.revise(ws, id, data))

export const useRetireContextEntry = () => useEntryMutation((ws, id: string) => contextEntriesApi.retire(ws, id))
export const useApproveContextEntry = () => useEntryMutation((ws, id: string) => contextEntriesApi.approve(ws, id))
export const useRejectContextEntry = () => useEntryMutation((ws, id: string) => contextEntriesApi.reject(ws, id))

export function useRefreshInsights() {
  const { workspaceId } = useWorkspace()
  return useMutation({ mutationFn: () => contextEntriesApi.refreshInsights(workspaceId) })
}

export function useRefreshVoiceCard() {
  const { workspaceId } = useWorkspace()
  return useMutation({ mutationFn: () => contextEntriesApi.refreshVoice(workspaceId) })
}
