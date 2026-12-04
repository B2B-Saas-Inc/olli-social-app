import { useCallback } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { useActionCable } from './useActionCable'
import { useIsSubscriptionBlocked } from './useSubscriptionBlock'
import { useWorkspace } from './useWorkspace'

// Refreshes the notification lists when the server announces a notification.
// Mount once, in the app layout.
export function useRealtimeNotifications() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const isBlocked = useIsSubscriptionBlocked()

  // The bell and the dashboard each cache their own page of the list under this
  // prefix. Both are refetched, so the server decides what each page holds.
  const refresh = useCallback(() => {
    queryClient.invalidateQueries({ queryKey: ['notifications', workspaceId] })
  }, [workspaceId, queryClient])

  const handleReceived = useCallback(
    (data: unknown) => {
      if ((data as { type?: string }).type === 'new_notification') refresh()
    },
    [refresh]
  )

  useActionCable({
    channel: 'NotificationChannel',
    params: { workspace_id: workspaceId },
    onReceived: handleReceived,
    // Fetches whatever was created while there was no subscription to announce it
    onConnected: refresh,
    enabled: !!workspaceId && !isBlocked,
  })
}
