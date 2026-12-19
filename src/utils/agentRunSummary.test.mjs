// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { agentRunNetworks, agentRunSummary } from './agentRunSummary.ts'

test('a finished run says what it left', () => {
  const output = { drafts: [{}, {}], needs_detail: [{}], missing: [], summary: '' }
  assert.equal(agentRunSummary({ status: 'succeeded', output }), '2 drafts, 1 question')
  assert.equal(agentRunSummary({ status: 'succeeded', output: { drafts: [], needs_detail: [{}] } }), '1 question')
  assert.equal(agentRunSummary({ status: 'succeeded', output: {} }), '0 drafts')
})

test('an unfinished or failed run says where it is', () => {
  assert.equal(agentRunSummary({ status: 'running', output: {} }), 'Writing')
  assert.equal(agentRunSummary({ status: 'queued', output: {} }), 'Waiting to start')
  assert.equal(agentRunSummary({ status: 'failed', output: {} }), "Didn't finish")
  assert.equal(agentRunSummary({ status: 'halted', output: {} }), 'Stopped')
})

test('networks read as names', () => {
  assert.equal(agentRunNetworks({ input: { goal: 'x', platforms: ['linkedin', 'twitter'] } }), 'LinkedIn, X')
})

test('the newer networks read as names too', () => {
  assert.equal(agentRunNetworks({ input: { goal: 'x', platforms: ['facebook', 'instagram', 'threads', 'bluesky'] } }),
    'Facebook, Instagram, Threads, Bluesky')
})
