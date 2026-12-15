// Calendar paging: every event in the range is fetched, not just the first page. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { allPages } from './allPages.ts'

// A fake API holding `total` events that serves pages of at most 100, as the backend does.
const api = (total) => {
  const rows = Array.from({ length: total }, (_, i) => ({ id: `e${i}` }))
  const calls = []
  const fetchPage = async (page, perPage) => {
    calls.push(page)
    const size = Math.min(perPage, 100)
    return { items: rows.slice((page - 1) * size, page * size), meta: { page, total_pages: Math.max(1, Math.ceil(total / size)) } }
  }
  return { rows, calls, fetchPage }
}

test('a calendar with 101 events keeps every event', async () => {
  const { rows, calls, fetchPage } = api(101)
  const events = await allPages(fetchPage)
  assert.equal(events.length, 101)
  assert.deepEqual(events.map((e) => e.id), rows.map((e) => e.id))
  assert.deepEqual(calls, [1, 2])
})

test('a busy range is read to its last page', async () => {
  const { calls, fetchPage } = api(250)
  assert.equal((await allPages(fetchPage)).length, 250)
  assert.deepEqual(calls, [1, 2, 3])
})

test('one page is one request', async () => {
  const { calls, fetchPage } = api(40)
  assert.equal((await allPages(fetchPage)).length, 40)
  assert.deepEqual(calls, [1])
})

test('an empty range or missing metadata stops after the first page', async () => {
  assert.deepEqual(await allPages(api(0).fetchPage), [])
  const calls = []
  const noMeta = async (page) => { calls.push(page); return { items: [{ id: 'x' }] } }
  assert.equal((await allPages(noMeta)).length, 1)
  assert.deepEqual(calls, [1])
})

test('the page limit stops a runaway listing', async () => {
  const calls = []
  const endless = async (page) => { calls.push(page); return { items: [{ id: page }], meta: { page, total_pages: 9999 } } }
  assert.equal((await allPages(endless, { maxPages: 3 })).length, 3)
  assert.deepEqual(calls, [1, 2, 3])
})
