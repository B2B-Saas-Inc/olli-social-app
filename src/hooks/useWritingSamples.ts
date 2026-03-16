import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useWorkspace } from './useWorkspace'
import { writingSamplesApi } from '@/api/writingSamples'
import type { CreateWritingSampleInput } from '@/api/writingSamples'

export function useWritingSamples() {
  const { workspaceId } = useWorkspace()

  return useQuery({
    queryKey: ['writing-samples', workspaceId],
    queryFn: () => writingSamplesApi.list(workspaceId),
    enabled: !!workspaceId,
  })
}

export function useCreateWritingSample() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: CreateWritingSampleInput) =>
      writingSamplesApi.create(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({
        queryKey: ['writing-samples', workspaceId],
      })
    },
  })
}

export function useDeleteWritingSample() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (sampleId: string) =>
      writingSamplesApi.destroy(workspaceId, sampleId),
    onSuccess: () => {
      queryClient.invalidateQueries({
        queryKey: ['writing-samples', workspaceId],
      })
    },
  })
}
