import { useEffect, useRef, useCallback, useState } from 'react'
import { createConsumer, type Consumer, type Subscription } from '@rails/actioncable'
import { getToken } from '@/api/client'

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

// One connection shared by every subscription
let cable: Consumer | null = null
let cableRefCount = 0

function acquireCable(): Consumer {
  cable ??= createConsumer(cableUrl)
  cableRefCount++
  return cable
}

function releaseCable() {
  cableRefCount--
  // Closed a tick later, so a remount (React StrictMode, or one page replacing
  // another) reuses the connection. Action Cable leaves a socket open if it is
  // disconnected while still connecting.
  setTimeout(() => {
    if (cableRefCount === 0 && cable) {
      cable.disconnect()
      cable = null
    }
  })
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

    // Action Cable reconnects and resubscribes by itself after a dropped connection
    const subscription = acquireCable().subscriptions.create(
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
        rejected() {
          setIsConnected(false)
        },
      }
    )
    subscriptionRef.current = subscription

    return () => {
      subscription.unsubscribe()
      subscriptionRef.current = null
      releaseCable()
      setIsConnected(false)
    }
  }, [enabled, channel, paramsKey])

  const perform = useCallback((action: string, data?: Record<string, unknown>) => {
    subscriptionRef.current?.perform(action, data)
  }, [])

  return { isConnected, perform }
}
