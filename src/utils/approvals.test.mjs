// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { approvalByline, approvalKind, approvalTime, postingAccounts } from './approvals.ts'

test('a draft the agents wrote is the author\'s to approve', () => {
  const draft = { agent_run_id: 'run-1', automation_run_id: null, user: { id: 'u1' } }
  assert.equal(approvalKind(draft, 'u1'), 'mine')
  assert.equal(approvalKind(draft, 'u2'), 'teammate')
  assert.equal(approvalKind({ agent_run_id: 'run-1', automation_run_id: 'auto-1', user: { id: 'u1' } }, 'u1'), 'automation')
  assert.equal(approvalKind({ agent_run_id: null, automation_run_id: 'auto-1' }, 'u1'), 'automation')
})

test('only the reader\'s usable accounts on the network, personal first', () => {
  const account = (id, extra) => ({ id, mine: true, destination: true, needs_reconnect: false, platform: 'linkedin', account_type: 'personal', ...extra })
  const accounts = [
    account('page', { account_type: 'organization' }),
    account('me'),
    account('theirs', { mine: false }),
    account('stale', { needs_reconnect: true }),
    account('x', { platform: 'twitter' }),
    account('unchosen', { destination: false }),
  ]
  assert.deepEqual(postingAccounts(accounts, 'linkedin').map((a) => a.id), ['me', 'page'])
  assert.deepEqual(postingAccounts(accounts, null), [])
})

test('the approve time follows the choice', () => {
  const now = new Date('2026-12-18T12:00:00Z')
  assert.equal(approvalTime('suggested', '', now), undefined)
  assert.equal(approvalTime('next_open_slot', '', now), 'next_open_slot')
  assert.equal(approvalTime('pick', '2026-12-19T09:00:00Z', now), '2026-12-19T09:00:00.000Z')
  assert.equal(approvalTime('pick', '2026-12-17T09:00:00Z', now), null)
  assert.equal(approvalTime('pick', '', now), null)
})

test('the byline names whose post it is', () => {
  assert.equal(approvalByline('mine'), 'for you')
  assert.equal(approvalByline('automation'), 'from an automation')
  assert.equal(approvalByline('teammate', 'Dana Reyes'), 'for Dana Reyes')
  assert.equal(approvalByline('teammate', null), 'for a teammate')
})
