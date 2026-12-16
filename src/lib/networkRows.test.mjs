import { test } from 'node:test'
import assert from 'node:assert/strict'
import { networkRows, reachReadings } from './networkRows.ts'

const stats = (platform, posts, extra = {}) => ({
  platform, posts, posts_with_numbers: posts, impressions: 0, likes: 0, comments: 0, shares: 0, clicks: 0,
  engagement: 0, synced_at: null, ...extra,
})
const coverage = (platform, unavailable = [], extra = {}) => ({
  platform, sync: 'automatic', status: 'ok', missing_permission: null, message: null, next_sync_at: null,
  unavailable, ...extra,
})

test('marks a connected network with no posts in the period as empty', () => {
  const rows = networkRows(
    [stats('bluesky', 4, { likes: 2 })],
    [coverage('bluesky', ['impressions', 'views']), coverage('youtube', ['impressions', 'shares'])],
  )

  assert.deepEqual(rows.map((row) => [row.platform, row.empty]), [['bluesky', false], ['youtube', true]])
})

test('counts a network whose totals report zero posts as empty', () => {
  const [row] = networkRows([stats('threads', 0)], [coverage('threads')])

  assert.equal(row.empty, true)
})

test('leaves networks with no posts out of the reach sentence', () => {
  const rows = networkRows(
    [stats('linkedin', 3, { impressions: 120 }), stats('bluesky', 4)],
    [
      coverage('linkedin', ['views']),
      coverage('bluesky', ['impressions', 'views']),
      coverage('threads', ['impressions', 'views', 'likes', 'comments', 'shares'], { status: 'needs_permission' }),
      coverage('youtube', ['impressions', 'shares']),
    ],
  )

  assert.deepEqual(reachReadings(rows), [
    { name: 'LinkedIn', impressions: 120 },
    { name: 'Bluesky', impressions: null },
  ])
})
