import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { brandKitApi } from '@/api/brandKit'
import type { StudioBrandKit } from '@/lib/studio/types'

const key = (workspaceId: string) => ['brand-kit', workspaceId] as const

export function useBrandKit(workspaceId: string, enabled = true) {
  return useQuery({
    queryKey: key(workspaceId),
    queryFn: () => brandKitApi.get(workspaceId),
    enabled: !!workspaceId && enabled,
    staleTime: 1000 * 60 * 5,
  })
}

export function useUpdateBrandKit(workspaceId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (kit: Parameters<typeof brandKitApi.update>[1]) => brandKitApi.update(workspaceId, kit),
    onSuccess: (kit: StudioBrandKit) => {
      queryClient.setQueryData(key(workspaceId), kit)
      // Pages drawn in the brand follow the kit, so their previews are stale now.
      queryClient.invalidateQueries({ queryKey: ['bio-page', workspaceId] })
    },
  })
}
