import { useQuery } from '@tanstack/react-query'
import { postingWindowsApi } from '@/api/postingWindows'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { useRole } from '@/hooks/useRole'
import { outsideNotice } from '@/utils/postingWindows'

export const postingWindowsKey = (workspaceId: string) => ['posting_windows', workspaceId] as const

/** The workspace's posting windows and rules, while the module is on. */
export function usePostingWindows(workspaceId: string) {
  const enabled = useModuleFlag('posting_windows')
  const query = useQuery({
    queryKey: postingWindowsKey(workspaceId),
    queryFn: () => postingWindowsApi.list(workspaceId),
    enabled: enabled && !!workspaceId,
    staleTime: 60_000,
  })
  return { enabled, ...query }
}

/** Spec 8.5: what to say next to the time picker for this time and these networks. */
export function useWindowNotice(workspaceId: string, when: Date | null, platforms: string[]) {
  const { data } = usePostingWindows(workspaceId)
  const { isAdmin } = useRole()
  if (!data || !when || Number.isNaN(when.getTime())) return null
  return outsideNotice(data.windows, when, data.timeZone, platforms, data.settings.outside_window_policy, isAdmin)
}
