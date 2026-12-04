import { useEffect, useRef, useCallback, useState } from 'react'
import { createConsumer } from '@rails/actioncable'
import { getToken } from '@/api/client'
import { createCableSubscriptions } from '@/lib/cableSubscriptions'

interface UseActionCableOptions {
  channel: string
  params?: Record<string, string>
  onReceived: (data: unknown) => void
  onConnected?: () => void
  onDisconnected?: () => void
  enabled?: boolean
}

const API_URL = import.meta.env.VITE_API_URL || 'http://localhost:3000/v1'

// Called on every connection attempt, so a reconnect sends the current token.
// The server reads it from the query: a browser cannot set headers on a WebSocket.
function cableUrl() {
  const baseUrl = API_URL.replace(/\/v1\/?$/, '')
  return `${baseUrl}/cable?token=${encodeURIComponent(getToken() ?? '')}`
}

const subscribe = createCableSubscriptions(() => createConsumer(cableUrl))

export function useActionCable({
  channel,
  params = {},
  onReceived,
  onConnected,
  onDisconnected,
  enabled = true,
}: UseActionCableOptions) {
  const subscriptionRef = useRef<ReturnType<typeof subscribe> | null>(null)
  const [isConnected, setIsConnected] = useState(false)

  // Stable callback refs
  const onReceivedRef = useRef(onReceived)
  onReceivedRef.current = onReceived
  const onConnectedRef = useRef(onConnected)
  onConnectedRef.current = onConnected
  const onDisconnectedRef = useRef(onDisconnected)
  onDisconnectedRef.current = onDisconnected

  // Callers pass a new params object on every render, so compare its contents
  const paramsKey = JSON.stringify(params)

  useEffect(() => {
    if (!enabled || !getToken()) return

    const subscription = subscribe(
      { ...(JSON.parse(paramsKey) as Record<string, string>), channel },
      {
        received(data: unknown) {
          onReceivedRef.current(data)
        },
        connected() {
          setIsConnected(true)
          onConnectedRef.current?.()
        },
        disconnected() {
          setIsConnected(false)
          onDisconnectedRef.current?.()
        },
      }
    )
    subscriptionRef.current = subscription

    return () => {
      subscription.unsubscribe()
      subscriptionRef.current = null
      setIsConnected(false)
    }
  }, [enabled, channel, paramsKey])

  const perform = useCallback((action: string, data?: Record<string, unknown>) => {
    subscriptionRef.current?.perform(action, data)
  }, [])

  return { isConnected, perform }
}
