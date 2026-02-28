import { useCallback, useRef } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { useActionCable } from './useActionCable'
import { useWorkspace } from './useWorkspace'
import type { Notification } from '@/types'

interface NotificationCableData {
  type: 'new_notification'
  notification: {
    id: string
    type: string
    attributes: {
      notification_type: string
      title: string
      body: string | null
      data: Record<string, unknown> | null
      read: boolean
      read_at: string | null
      created_at: string
    }
  }
}

// Simple toast notification (replace with your toast library)
function showToast(title: string, body: string | null) {
  // If using a toast library like react-hot-toast or sonner:
  // toast(title, { description: body || undefined })

  // Fallback: use browser Notification API if permitted
  if ('Notification' in window && window.Notification.permission === 'granted') {
    new window.Notification(title, {
      body: body || undefined,
      icon: '/favicon.ico',
    })
  }
}

export function useRealtimeNotifications() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const isWebSocketActive = useRef(false)

  const handleReceived = useCallback(
    (rawData: unknown) => {
      const data = rawData as NotificationCableData
      if (data.type !== 'new_notification' || !data.notification) return

      const notification: Notification & { id: string } = {
        id: data.notification.id,
        ...data.notification.attributes,
      }

      // Prepend to existing notifications in TanStack Query cache
      queryClient.setQueryData(
        ['notifications', workspaceId],
        (oldData: { notifications: Notification[]; meta?: unknown } | undefined) => {
          if (!oldData) return { notifications: [notification] }
          return {
            ...oldData,
            notifications: [notification, ...oldData.notifications],
          }
        }
      )

      // Show toast
      showToast(notification.title, notification.body)
    },
    [workspaceId, queryClient]
  )

  const handleConnected = useCallback(() => {
    isWebSocketActive.current = true
  }, [])

  const handleDisconnected = useCallback(() => {
    isWebSocketActive.current = false
  }, [])

  const { isConnected } = useActionCable({
    channel: 'NotificationChannel',
    params: { workspace_id: workspaceId },
    onReceived: handleReceived,
    onConnected: handleConnected,
    onDisconnected: handleDisconnected,
    enabled: !!workspaceId,
  })

  return {
    isConnected,
    isWebSocketActive: isWebSocketActive.current,
  }
}
