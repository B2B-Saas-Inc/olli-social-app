// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test, beforeEach, mock } from 'node:test'
import assert from 'node:assert/strict'
import { QueryClient } from '@tanstack/react-query'
import { createActivityRefresher, REFRESH_DELAY_MS } from './activityRefresh.ts'

const KEYS = {
  draftList: ['drafts', 'w1', { page: 1 }],
  campaignList: ['campaigns', 'w1', '', 1],
  campaignDetail: ['campaign', 'w1', 'c1'],
  myCampaigns: ['my-campaigns', 'w1'],
  month: ['calendar_events', 'w1', '2026-12-01', '2026-12-31'],
  linkedEvent: ['calendar_events', 'w1', 'linked', 'e1'],
  members: ['memberships', 'w1'],
  ownRole: ['memberships', 'w1', 'own-role', 'u1'],
  invitations: ['invitations', 'w1'],
  otherWorkspace: ['drafts', 'w2', { page: 1 }],
}

let client
let refresher

beforeEach(() => {
  mock.timers.reset()
  mock.timers.enable({ apis: ['setTimeout'] })
  client = new QueryClient()
  Object.values(KEYS).forEach((key) => client.setQueryData(key, []))
  refresher = createActivityRefresher(client, 'w1')
})

const stale = () =>
  Object.keys(KEYS).filter((name) => client.getQueryState(KEYS[name]).isInvalidated)

function after(...types) {
  types.forEach((type) => refresher.received({ type, id: 'x' }))
  mock.timers.tick(REFRESH_DELAY_MS)
  return stale()
}

test('a draft event refreshes the draft lists of this workspace only', () => {
  assert.deepEqual(after('draft_updated'), ['draftList'])
})

test('a campaign event refreshes the lists and the open campaign', () => {
  assert.deepEqual(after('campaign_updated'), ['campaignList', 'campaignDetail', 'myCampaigns'])
})

test('a deleted campaign also refreshes the drafts and events it held', () => {
  assert.deepEqual(after('campaign_deleted'), [
    'draftList', 'campaignList', 'campaignDetail', 'myCampaigns', 'month',
  ])
})

test('a calendar event leaves the one-time linked lookup alone', () => {
  assert.deepEqual(after('calendar_event_deleted'), ['month'])
})

test('a joined member refreshes members, own role and pending invitations', () => {
  assert.deepEqual(after('member_joined'), ['members', 'ownRole', 'invitations'])
})

test('events arriving together refetch each list once', () => {
  const invalidate = mock.method(client, 'invalidateQueries')

  after('draft_updated', 'draft_deleted', 'draft_updated')

  assert.equal(invalidate.mock.callCount(), 1)
})

test('a steady stream of events cannot postpone the refresh', () => {
  refresher.received({ type: 'draft_updated' })
  mock.timers.tick(REFRESH_DELAY_MS - 1)
  refresher.received({ type: 'draft_updated' })
  mock.timers.tick(1)

  assert.deepEqual(stale(), ['draftList'])
})

test('connecting refreshes every list the feed covers', () => {
  refresher.refreshAll()
  mock.timers.tick(REFRESH_DELAY_MS)

  assert.deepEqual(stale(), Object.keys(KEYS).filter((n) => n !== 'linkedEvent' && n !== 'otherWorkspace'))
})

test('unknown and malformed messages are ignored', () => {
  assert.deepEqual(after('constructor', 'something_else', undefined), [])
  refresher.received(null)
})

test('nothing is refreshed after cancel', () => {
  refresher.received({ type: 'draft_updated' })
  refresher.cancel()
  mock.timers.tick(REFRESH_DELAY_MS)

  assert.deepEqual(stale(), [])
})
