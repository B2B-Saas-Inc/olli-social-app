// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import {
  actionLabel,
  actionStatusText,
  anyInFlight,
  canPress,
  commentLimit,
  latestAction,
  metricEntries,
  selfReported,
  verificationLabel,
} from './amplification.ts'
import { parseSocialUrl } from './socialUrlParser.ts'

const action = (over = {}) => ({
  id: 'a1', platform: 'linkedin', kind: 'repost', status: 'verified', proof_id: 'urn:li:share:1',
  error_message: null, source: 'web', verified_at: null, created_at: '2026-12-10T10:00:00Z', ...over,
})

test('LinkedIn repost reads as a reshare; other networks say repost', () => {
  assert.equal(actionLabel('repost', 'linkedin'), 'Reshare as me')
  assert.equal(actionLabel('repost', 'twitter'), 'Repost')
  assert.equal(actionLabel('like', 'bluesky'), 'Like')
  assert.equal(actionLabel('comment', 'linkedin'), 'Comment')
})

test('picks the newest attempt for that network and action', () => {
  const older = action({ id: 'old', status: 'failed', created_at: '2026-12-09T10:00:00Z' })
  const newer = action({ id: 'new', status: 'pending', created_at: '2026-12-10T11:00:00Z' })
  const other = action({ id: 'x', platform: 'twitter' })
  assert.equal(latestAction([older, other, newer], 'linkedin', 'repost').id, 'new')
  assert.equal(latestAction([older], 'linkedin', 'like'), undefined)
  assert.equal(latestAction(undefined, 'linkedin', 'like'), undefined)
})

test('keeps polling only while an action waits for its network', () => {
  assert.equal(anyInFlight([{ my_actions: [action({ status: 'sending' })] }]), true)
  assert.equal(anyInFlight([{ my_actions: [action({ status: 'pending' })] }, { my_actions: [] }]), true)
  assert.equal(anyInFlight([{ my_actions: [action()] }, {}]), false)
  assert.equal(anyInFlight(undefined), false)
})

test('says what happened, honestly, for each status', () => {
  assert.equal(actionStatusText(undefined), null)
  assert.equal(actionStatusText(action({ status: 'pending' })), 'Sending to LinkedIn…')
  assert.equal(actionStatusText(action()), 'Done. LinkedIn confirmed it.')
  assert.equal(actionStatusText(action({ status: 'failed', error_message: 'Reconnect LinkedIn.' })), 'Reconnect LinkedIn.')
  assert.equal(actionStatusText(action({ status: 'failed', platform: 'bluesky' })), 'Bluesky refused it. Nothing was posted.')
  assert.match(actionStatusText(action({ status: 'unconfirmed', platform: 'twitter' })), /^X did not answer/)
  assert.equal(actionStatusText(action({ status: 'self_reported', kind: 'share' })), 'Self-reported')
})

test('a button works when allowed and not already sent; failures can retry', () => {
  const allowed = { kind: 'repost', available: true, reason: null }
  assert.equal(canPress(allowed, undefined), true)
  assert.equal(canPress(allowed, action({ status: 'failed' })), true)
  assert.equal(canPress(allowed, action()), false)
  assert.equal(canPress(allowed, action({ status: 'unconfirmed' })), false)
  assert.equal(canPress(allowed, action({ status: 'sending' })), false)
  assert.equal(canPress({ ...allowed, available: false, reason: 'Connect' }, undefined), false)
})

test('self-report is per network', () => {
  const share = action({ kind: 'share', status: 'self_reported', platform: 'facebook' })
  assert.equal(selfReported([share], 'facebook'), true)
  assert.equal(selfReported([share], 'instagram'), false)
})

test('participant labels', () => {
  assert.equal(verificationLabel('verified'), 'Verified')
  assert.equal(verificationLabel('self_reported'), 'Self-reported')
  assert.equal(verificationLabel('pending'), 'Joined')
  assert.equal(verificationLabel(undefined), 'Joined')
})

test('metric chips show reach first and keep synced zeros', () => {
  assert.deepEqual(metricEntries({ likes: 0, impressions: 120, by_network: {}, synced_at: 'x' }), [
    { key: 'impressions', value: 120 },
    { key: 'likes', value: 0 },
  ])
  assert.deepEqual(metricEntries(null), [])
  assert.deepEqual(metricEntries({}), [])
})

test('Bluesky comments are held to its 300-character posts', () => {
  assert.equal(commentLimit('bluesky'), 300)
  assert.equal(commentLimit('linkedin'), 1250)
})

test('reads Threads and Bluesky post links', () => {
  assert.deepEqual(parseSocialUrl('https://www.threads.net/@olli/post/C9abc_D-1'), { platform: 'threads', postId: 'C9abc_D-1' })
  assert.deepEqual(parseSocialUrl('https://bsky.app/profile/olli.social/post/3lbz2xk7q2c2p'), {
    platform: 'bluesky',
    postId: 'https://bsky.app/profile/olli.social/post/3lbz2xk7q2c2p',
  })
  assert.deepEqual(parseSocialUrl('https://x.com/olli/status/123'), { platform: 'twitter', postId: '123' })
})

test('knows a Reddit post link, and not a community or a lookalike site', () => {
  assert.deepEqual(parseSocialUrl('https://www.reddit.com/r/LearnFinnish/comments/1yqhb9a/some_quick_cheatsheets/'), { platform: 'reddit', postId: '1yqhb9a' })
  assert.equal(parseSocialUrl('https://www.reddit.com/r/LearnFinnish/'), null)
  assert.equal(parseSocialUrl('https://reddit.com.evil.example/r/a/comments/1yqhb9a/'), null)
})
