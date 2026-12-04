import { useEffect, useMemo } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { useActionCable } from './useActionCable'
import { useIsSubscriptionBlocked } from './useSubscriptionBlock'
import { useWorkspace } from './useWorkspace'
import { createActivityRefresher } from '@/lib/activityRefresh'

// Refreshes the drafts, campaigns, calendar and member lists when the server
// announces a change. Mount once, in the app layout.
export function useActivityFeed() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const isBlocked = useIsSubscriptionBlocked()

  const refresher = useMemo(
    () => createActivityRefresher(queryClient, workspaceId),
    [queryClient, workspaceId]
  )
  useEffect(() => refresher.cancel, [refresher])

  useActionCable({
    channel: 'ActivityFeedChannel',
    params: { workspace_id: workspaceId },
    onReceived: refresher.received,
    // Fetches whatever changed while there was no subscription to announce it
    onConnected: refresher.refreshAll,
    enabled: !!workspaceId && !isBlocked,
  })
}
