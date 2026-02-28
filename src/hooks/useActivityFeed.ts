import { useCallback } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { useActionCable } from './useActionCable'
import { useWorkspace } from './useWorkspace'

interface ActivityFeedEvent {
  type: string
  data: unknown
  timestamp: string
}

// Maps event types to the TanStack Query keys they should invalidate
const EVENT_QUERY_MAP: Record<string, string[]> = {
  draft_updated:          ['drafts'],
  campaign_updated:       ['campaigns'],
  calendar_event_updated: ['calendar_events'],
  member_joined:          ['memberships', 'workspaces'],
}

export function useActivityFeed() {
  const { workspaceId, workspaceSlug } = useWorkspace()
  const queryClient = useQueryClient()

  const handleReceived = useCallback(
    (rawData: unknown) => {
      const event = rawData as ActivityFeedEvent
      if (!event.type) return

      // Look up which query keys to invalidate for this event type
      const queryKeys = EVENT_QUERY_MAP[event.type]

      if (queryKeys) {
        queryKeys.forEach((key) => {
          // Invalidate queries using both workspaceId and workspaceSlug
          // since different hooks may use either as the query key parameter
          queryClient.invalidateQueries({ queryKey: [key, workspaceId] })
          if (workspaceSlug && workspaceSlug !== workspaceId) {
            queryClient.invalidateQueries({ queryKey: [key, workspaceSlug] })
          }
        })
      }

      // Also invalidate the general activity feed query if it exists
      queryClient.invalidateQueries({ queryKey: ['activity', workspaceId] })
    },
    [workspaceId, workspaceSlug, queryClient]
  )

  const { isConnected } = useActionCable({
    channel: 'ActivityFeedChannel',
    params: { workspace_id: workspaceId },
    onReceived: handleReceived,
    enabled: !!workspaceId,
  })

  return { isConnected }
}
