// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  claimSupportSession,
  isFromCustomer,
  loadThread,
  statusLabel,
  ticketPreview,
} from './support.ts'

const message = (id, fields = {}) => ({
  id, content: id, author_type: 'customer', created_at: `2026-01-01T00:00:0${id}Z`, is_private: false, ...fields,
})

function memoryStorage() {
  const items = new Map()
  return { getItem: (key) => items.get(key) ?? null, setItem: (key, value) => items.set(key, value) }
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
