import type { Consumer, Subscription } from '@rails/actioncable'

export interface CableListener {
  received: (data: unknown) => void
  connected: () => void
  disconnected: () => void
}

interface SharedSubscription {
  subscription: Subscription
  listeners: Set<CableListener>
  isConnected: boolean
}

// One connection, and one subscription for each channel and set of params,
// however many components listen. The server keeps a single subscription per
// identifier and answers only the first request for it, so a second one from
// the same browser is never confirmed and Action Cable resends it twice a second.
export function createCableSubscriptions(openConsumer: () => Consumer) {
  let consumer: Consumer | null = null
  const channels = new Map<string, SharedSubscription>()

  function open(key: string, params: Record<string, string>) {
    consumer ??= openConsumer()
    const listeners = new Set<CableListener>()
    const shared = { listeners, isConnected: false } as SharedSubscription
    // Action Cable reconnects and resubscribes by itself after a dropped connection
    shared.subscription = consumer.subscriptions.create(params as { channel: string }, {
      received(data: unknown) {
        listeners.forEach((listener) => listener.received(data))
      },
      connected() {
        shared.isConnected = true
        listeners.forEach((listener) => listener.connected())
      },
      disconnected() {
        shared.isConnected = false
        listeners.forEach((listener) => listener.disconnected())
      },
      rejected() {
        // Action Cable has dropped it, so the next listener asks again
        channels.delete(key)
        shared.isConnected = false
        listeners.forEach((listener) => listener.disconnected())
      },
    })
    channels.set(key, shared)
    return shared
  }

  function closeIfUnused(key: string, shared: SharedSubscription) {
    if (shared.listeners.size > 0) return
    if (channels.get(key) === shared) {
      shared.subscription.unsubscribe()
      channels.delete(key)
    }
    if (channels.size === 0 && consumer) {
      consumer.disconnect()
      consumer = null
    }
  }

  return function subscribe(params: Record<string, string>, listener: CableListener) {
    const key = JSON.stringify(params)
    const shared = channels.get(key) ?? open(key, params)
    shared.listeners.add(listener)

    // The server confirmed this subscription before the listener arrived
    if (shared.isConnected) {
      queueMicrotask(() => {
        if (shared.isConnected && shared.listeners.has(listener)) listener.connected()
      })
    }

    return {
      perform(action: string, data?: Record<string, unknown>) {
        shared.subscription.perform(action, data)
      },
      unsubscribe() {
        shared.listeners.delete(listener)
        // Closed a tick later, so a remount (React StrictMode, or one page replacing
        // another) keeps the subscription. Action Cable leaves a socket open if it is
        // disconnected while still connecting.
        setTimeout(() => closeIfUnused(key, shared))
      },
    }
  }
}
