// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test, beforeEach } from 'node:test'
import assert from 'node:assert/strict'
import { setTimeout as sleep } from 'node:timers/promises'
import { adapters, createConsumer } from '@rails/actioncable'
import { createCableSubscriptions } from './cableSubscriptions.ts'

// What the real client expects of a browser
globalThis.addEventListener ??= () => {}
globalThis.removeEventListener ??= () => {}

// Answers as ActionCable::Connection::Subscriptions does: one subscription per
// identifier, and silence for a second request for one it already holds.
class FakeServer {
  static CONNECTING = 0
  static OPEN = 1
  static CLOSING = 2
  static CLOSED = 3
  static sockets = []

  constructor() {
    this.readyState = FakeServer.CONNECTING
    this.protocol = 'actioncable-v1-json'
    this.commands = []
    this.held = new Set()
    this.rejecting = false
    FakeServer.sockets.push(this)
    setImmediate(() => {
      this.readyState = FakeServer.OPEN
      this.onopen()
      this.emit({ type: 'welcome' })
    })
  }

  send(raw) {
    const { command, identifier } = JSON.parse(raw)
    this.commands.push(command)
    if (command === 'unsubscribe') return void this.held.delete(identifier)
    if (this.held.has(identifier)) return
    if (this.rejecting) return void setImmediate(() => this.emit({ type: 'reject_subscription', identifier }))
    this.held.add(identifier)
    setImmediate(() => this.emit({ type: 'confirm_subscription', identifier }))
  }

  emit(payload) {
    this.onmessage({ data: JSON.stringify(payload) })
  }

  broadcast(message) {
    this.held.forEach((identifier) => this.emit({ identifier, message }))
  }

  close() {
    this.readyState = FakeServer.CLOSED
    this.onclose()
  }
}
adapters.WebSocket = FakeServer

const PARAMS = { workspace_id: 'w1', channel: 'NotificationChannel' }
// Longer than the 500ms after which Action Cable resends an unconfirmed subscribe
const PAST_RETRY = 700

function listener() {
  const seen = { connected: 0, disconnected: 0, received: [] }
  return {
    seen,
    connected: () => seen.connected++,
    disconnected: () => seen.disconnected++,
    received: (data) => seen.received.push(data),
  }
}

let subscribe
beforeEach(() => {
  FakeServer.sockets = []
  subscribe = createCableSubscriptions(() => createConsumer('ws://api.test/cable'))
})

const subscribes = () => FakeServer.sockets[0].commands.filter((c) => c === 'subscribe').length

async function close(...handles) {
  handles.forEach((handle) => handle.unsubscribe())
  await sleep(10)
}

test('a listener joining a confirmed subscription is told it is connected, without asking again', async () => {
  const layout = listener()
  const first = subscribe(PARAMS, layout)
  await sleep(20)
  const inbox = listener()
  const second = subscribe(PARAMS, inbox)
  await sleep(PAST_RETRY)

  assert.equal(layout.seen.connected, 1)
  assert.equal(inbox.seen.connected, 1)
  assert.equal(subscribes(), 1)
  await close(first, second)
})

test('listeners that arrive together are each told once', async () => {
  const [a, b] = [listener(), listener()]
  const handles = [subscribe(PARAMS, a), subscribe(PARAMS, b)]
  await sleep(PAST_RETRY)

  assert.deepEqual([a.seen.connected, b.seen.connected], [1, 1])
  assert.equal(subscribes(), 1)
  await close(...handles)
})

test('a broadcast reaches every listener, and one leaving keeps the others subscribed', async () => {
  const [layout, inbox] = [listener(), listener()]
  const first = subscribe(PARAMS, layout)
  const second = subscribe(PARAMS, inbox)
  await sleep(20)
  FakeServer.sockets[0].broadcast({ n: 1 })
  await close(second)
  FakeServer.sockets[0].broadcast({ n: 2 })

  assert.deepEqual(layout.seen.received, [{ n: 1 }, { n: 2 }])
  assert.deepEqual(inbox.seen.received, [{ n: 1 }])
  assert.ok(!FakeServer.sockets[0].commands.includes('unsubscribe'))
  await close(first)
})

test('the last listener to leave unsubscribes and closes the socket', async () => {
  const handle = subscribe(PARAMS, listener())
  await sleep(20)
  await close(handle)

  assert.deepEqual(FakeServer.sockets[0].commands, ['subscribe', 'unsubscribe'])
  assert.equal(FakeServer.sockets[0].readyState, FakeServer.CLOSED)
})

test('a remount in the same tick keeps the subscription', async () => {
  const first = subscribe(PARAMS, listener())
  await sleep(20)
  first.unsubscribe()
  const again = listener()
  const second = subscribe(PARAMS, again)
  await sleep(20)

  assert.equal(again.seen.connected, 1)
  assert.equal(FakeServer.sockets.length, 1)
  assert.deepEqual(FakeServer.sockets[0].commands, ['subscribe'])
  await close(second)
})

test('a refused subscription is asked for again by the next listener', async () => {
  const keep = subscribe({ channel: 'Other' }, listener())
  await sleep(20)
  FakeServer.sockets[0].rejecting = true
  const refused = listener()
  const first = subscribe(PARAMS, refused)
  await sleep(20)
  FakeServer.sockets[0].rejecting = false
  const next = listener()
  const second = subscribe(PARAMS, next)
  await sleep(20)

  assert.equal(refused.seen.connected, 0)
  assert.equal(next.seen.connected, 1)
  await close(keep, first, second)
})
