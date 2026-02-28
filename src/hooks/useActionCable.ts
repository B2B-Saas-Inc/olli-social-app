import { useEffect, useRef, useCallback, useState } from 'react'
import { getToken } from '@/api/client'

interface Subscription {
  unsubscribe: () => void
  perform: (action: string, data?: Record<string, unknown>) => void
}

interface Cable {
  subscriptions: {
    create: (
      channelParams: Record<string, string>,
      handlers: {
        received?: (data: unknown) => void
        connected?: () => void
        disconnected?: () => void
        rejected?: () => void
      }
    ) => Subscription
  }
  disconnect: () => void
}

interface UseActionCableOptions {
  channel: string
  params?: Record<string, string>
  onReceived: (data: unknown) => void
  onConnected?: () => void
  onDisconnected?: () => void
  enabled?: boolean
}

// Module-level cable connection singleton
let cableInstance: Cable | null = null
let cableRefCount = 0

function getOrCreateCable(): Cable | null {
  const token = getToken()
  if (!token) return null

  if (cableInstance) {
    cableRefCount++
    return cableInstance
  }

  // Determine WebSocket URL
  const apiUrl = import.meta.env.VITE_API_URL || 'http://localhost:3000/api/v1'
  const baseUrl = apiUrl.replace(/\/api\/v1$/, '').replace(/^http/, 'ws')
  const cableUrl = `${baseUrl}/cable?token=${encodeURIComponent(token)}`

  // Use ActionCable consumer from @rails/actioncable
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const ActionCable = (window as any).ActionCable || require('@rails/actioncable')
  cableInstance = ActionCable.createConsumer(cableUrl) as Cable
  cableRefCount = 1
  return cableInstance
}

function releaseCable() {
  cableRefCount--
  if (cableRefCount <= 0 && cableInstance) {
    cableInstance.disconnect()
    cableInstance = null
    cableRefCount = 0
  }
}

export function useActionCable({
  channel,
  params = {},
  onReceived,
  onConnected,
  onDisconnected,
  enabled = true,
}: UseActionCableOptions) {
  const subscriptionRef = useRef<Subscription | null>(null)
  const reconnectTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null)
  const reconnectAttemptRef = useRef(0)
  const [isConnected, setIsConnected] = useState(false)

  // Stable callback refs
  const onReceivedRef = useRef(onReceived)
  onReceivedRef.current = onReceived
  const onConnectedRef = useRef(onConnected)
  onConnectedRef.current = onConnected
  const onDisconnectedRef = useRef(onDisconnected)
  onDisconnectedRef.current = onDisconnected

  const subscribe = useCallback(() => {
    const cable = getOrCreateCable()
    if (!cable) return

    // Unsubscribe existing
    if (subscriptionRef.current) {
      subscriptionRef.current.unsubscribe()
      subscriptionRef.current = null
    }

    const channelParams = { channel, ...params }

    subscriptionRef.current = cable.subscriptions.create(channelParams, {
      received(data: unknown) {
        onReceivedRef.current(data)
      },
      connected() {
        setIsConnected(true)
        reconnectAttemptRef.current = 0
        onConnectedRef.current?.()
      },
      disconnected() {
        setIsConnected(false)
        onDisconnectedRef.current?.()

        // Auto-reconnect with exponential backoff
        const attempt = reconnectAttemptRef.current
        if (attempt < 5) {
          const delay = Math.min(1000 * Math.pow(2, attempt), 30000)
          reconnectTimerRef.current = setTimeout(() => {
            reconnectAttemptRef.current++
            subscribe()
          }, delay)
        }
      },
      rejected() {
        setIsConnected(false)
      },
    })
  }, [channel, params])

  useEffect(() => {
    if (!enabled) return

    subscribe()

    return () => {
      if (reconnectTimerRef.current) {
        clearTimeout(reconnectTimerRef.current)
        reconnectTimerRef.current = null
      }
      if (subscriptionRef.current) {
        subscriptionRef.current.unsubscribe()
        subscriptionRef.current = null
      }
      releaseCable()
      setIsConnected(false)
    }
  }, [enabled, subscribe])

  const perform = useCallback((action: string, data?: Record<string, unknown>) => {
    subscriptionRef.current?.perform(action, data)
  }, [])

  return { isConnected, perform }
}
