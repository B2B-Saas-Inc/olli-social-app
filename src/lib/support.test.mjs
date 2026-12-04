// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  claimSupportSession,
  isFromCustomer,
  keepSupportSession,
  loadThread,
  maskReplayRequest,
  statusLabel,
  ticketPreview,
} from './support.ts'

const message = (id, fields = {}) => ({
  id, content: id, author_type: 'customer', created_at: `2026-01-01T00:00:0${id}Z`, is_private: false, ...fields,
})

function memoryStorage() {
  const items = new Map()
  return {
    getItem: (key) => items.get(key) ?? null,
    setItem: (key, value) => items.set(key, value),
    removeItem: (key) => items.delete(key),
  }
}

test('a ticket preview reads the last message, which PostHog sends as a string', () => {
  assert.equal(ticketPreview({ last_message: 'Hello\n\nthere' }), 'Hello there')
  assert.equal(ticketPreview({}), 'New ticket')
  assert.equal(ticketPreview({ last_message: 'abcdef' }, 3), 'abc...')
})

test('every author but the customer is the support side', () => {
  assert.equal(isFromCustomer(message('1')), true)
  for (const author_type of ['support', 'human', 'AI']) {
    assert.equal(isFromCustomer(message('1', { author_type })), false)
  }
})

test('statuses are labelled, and an unknown one is shown as it came', () => {
  assert.equal(statusLabel('on_hold'), 'On hold')
  assert.equal(statusLabel('escalated'), 'escalated')
})

test('a long thread is read page by page, without internal notes', async () => {
  const asked = []
  const pages = [
    { messages: [message('1'), message('2', { is_private: true })], has_more: true, unread_count: 1 },
    { messages: [message('3')], has_more: false, unread_count: 1 },
  ]
  const thread = await loadThread(async (after) => { asked.push(after); return pages.shift() })

  assert.deepEqual(thread.messages.map((m) => m.id), ['1', '3'])
  assert.equal(thread.unread, 1)
  assert.deepEqual(asked, [undefined, '2026-01-01T00:00:02Z'])
})

test('paging stops when a page adds nothing', async () => {
  let calls = 0
  await loadThread(async () => { calls += 1; return { messages: [message('1')], has_more: true, unread_count: 0 } })

  assert.equal(calls, 2)
})

test('a thread that cannot be read is an error, not an empty thread', async () => {
  await assert.rejects(loadThread(async () => null))
})

test('a support session is dropped only when a different user takes it over', () => {
  const storage = memoryStorage()

  assert.equal(claimSupportSession('a', storage), false)
  assert.equal(claimSupportSession('a', storage), false)
  assert.equal(claimSupportSession('b', storage), true)
  assert.equal(claimSupportSession('b', storage), false)
})

test('a reset that drops the ticket key has it put back, and asks for a page load', () => {
  const storage = memoryStorage()
  storage.setItem('ph_conv_phc_key', 'kept')

  // posthog-js removes the key, then starts a new one at once
  const reload = keepSupportSession('phc_key', storage, () => storage.setItem('ph_conv_phc_key', 'new'))

  assert.equal(reload, true)
  assert.equal(storage.getItem('ph_conv_phc_key'), 'kept')
})

test('a reset that leaves the ticket key alone asks for nothing', () => {
  const storage = memoryStorage()
  let resets = 0

  assert.equal(keepSupportSession('phc_key', storage, () => { resets += 1 }), false)
  storage.setItem('ph_conv_phc_key', 'kept')
  assert.equal(keepSupportSession('phc_key', storage, () => { resets += 1 }), false)
  assert.equal(resets, 2)
})

test('session replays get no key to anyone\'s tickets', () => {
  const masked = maskReplayRequest({
    name: 'https://api.ollisocial.com/ingest/api/conversations/v1/widget/tickets?limit=50&identity_distinct_id=u1&identity_hash=abc123&identity_hash_email=def456&widget_session_id=s1#x',
    requestBody: '{"identity_hash":"abc123"}',
    responseBody: '{"data":{"identity_hash":"abc123"}}',
    status: 200,
  })

  assert.equal(
    masked.name,
    'https://api.ollisocial.com/ingest/api/conversations/v1/widget/tickets?limit=50&identity_distinct_id=u1&identity_hash=redacted&identity_hash_email=redacted&widget_session_id=redacted#x'
  )
  assert.equal(masked.requestBody, undefined)
  assert.equal(masked.responseBody, undefined)
  assert.equal(masked.status, 200)
})
