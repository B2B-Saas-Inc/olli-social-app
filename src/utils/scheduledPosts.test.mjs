// The Dashboard's Scheduled feed: ascending, grouped by day in the workspace's zone. Run with: npm test
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { dayHeading, timeLabel, upcomingByDay } from './scheduledPosts.ts'

const now = new Date('2026-12-11T15:00:00Z')
const post = (id, scheduled_for, status = 'scheduled') => ({ id, scheduled_for, status })

test('days read as Today, Tomorrow, then the date', () => {
  assert.equal(dayHeading('2026-12-11', '2026-12-11'), 'Today')
  assert.equal(dayHeading('2026-12-12', '2026-12-11'), 'Tomorrow')
  assert.equal(dayHeading('2026-12-15', '2026-12-11'), 'Tue, Dec 15')
  assert.equal(dayHeading('2027-01-04', '2026-12-11'), 'Mon, Jan 4, 2027')
})

test('times are read on the zone\'s wall clock', () => {
  assert.equal(timeLabel('2026-12-11T17:30:00Z', 'America/New_York'), '12:30 PM')
  assert.equal(timeLabel('2026-12-11T17:30:00Z', 'Asia/Tokyo'), '2:30 AM')
})

test('upcoming posts are ascending and grouped by day', () => {
  const groups = upcomingByDay([
    post('c', '2026-12-15T14:00:00Z'),
    post('a', '2026-12-11T20:00:00Z'),
    post('b', '2026-12-12T14:00:00Z'),
    post('b2', '2026-12-12T09:00:00Z'),
  ], now, 'UTC')
  assert.deepEqual(groups.map((g) => [g.heading, g.events.map((e) => e.id)]), [
    ['Today', ['a']], ['Tomorrow', ['b2', 'b']], ['Tue, Dec 15', ['c']],
  ])
})

test('past, published and failed posts are left out, and the list is capped', () => {
  const events = [
    post('past', '2026-12-11T14:00:00Z'),
    post('done', '2026-12-12T14:00:00Z', 'published'),
    post('failed', '2026-12-12T15:00:00Z', 'failed'),
    ...Array.from({ length: 12 }, (_, i) => post(`n${i}`, `2026-12-13T${String(8 + i).padStart(2, '0')}:00:00Z`)),
  ]
  const groups = upcomingByDay(events, now, 'UTC', 10)
  assert.equal(groups.flatMap((g) => g.events).length, 10)
  assert.ok(!groups.flatMap((g) => g.events).some((e) => ['past', 'done', 'failed'].includes(e.id)))
})

test('the day follows the workspace zone, not UTC', () => {
  // 03:00 UTC on Dec 12 is 10:00 PM Dec 11 in New York, so it is still Today there.
  assert.equal(upcomingByDay([post('late', '2026-12-12T03:00:00Z')], now, 'America/New_York')[0]?.heading, 'Today')
  // It is already Dec 12 in Tokyo, so 16:00 UTC that day (1:00 AM Dec 13 there) is Tomorrow.
  assert.equal(upcomingByDay([post('late', '2026-12-12T16:00:00Z')], now, 'Asia/Tokyo')[0]?.heading, 'Tomorrow')
})

test('no scheduled posts gives no groups', () => {
  assert.deepEqual(upcomingByDay([], now, 'UTC'), [])
})
