import { test } from 'node:test'
import assert from 'node:assert/strict'
import { change, periodRange, postsByDay } from './analyticsDays.ts'

const now = new Date(2026, 11, 24, 15)
const post = (platform: string, day: number, impressions: number) => ({
  platform, published_at: new Date(2026, 11, day, 9).toISOString(), impressions, likes: 2, comments: 1, shares: 0,
})

test('every day of the period is there, and posts add up on the day they went out', () => {
  const days = postsByDay([post('linkedin', 20, 100), post('threads', 20, 5), post('linkedin', 22, 1), post('linkedin', 1, 999)], periodRange('last_7_days', now))
  assert.equal(days.length, 8)
  const day = days.find((d) => d.date === '2026-12-20')!
  assert.deepEqual([day.impressions, day.engagement, day.posts], [105, 6, 2])
  assert.deepEqual(day.networks.map((n) => [n.platform, n.impressions]), [['linkedin', 100], ['threads', 5]])
  assert.equal(days.reduce((sum, d) => sum + d.posts, 0), 3)
})

test('month periods start on the first', () => {
  assert.equal(postsByDay([], periodRange('current_month', now)).length, 24)
  assert.equal(postsByDay([], periodRange('last_month', now)).length, 30)
})

test('a change is a whole percentage, and there is none without an earlier figure', () => {
  assert.deepEqual(change(150, 100), { direction: 'up', percent: 50 })
  assert.deepEqual(change(50, 100), { direction: 'down', percent: 50 })
  assert.deepEqual(change(1000, 1001), { direction: 'same', percent: 0 })
  assert.equal(change(5, 0), null)
})
