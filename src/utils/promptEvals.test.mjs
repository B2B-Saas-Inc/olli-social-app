// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { anyRunning, canEvaluate, evalFindings, promptLabel, promptState } from './promptEvals.ts'

const prompt = (released, served) => ({ name: 'agent_writer_linkedin', released_version: released, served_version: served })
const evalOf = (extra) => ({ id: 'e', prompt_name: 'agent_writer_linkedin', version: 4, baseline_version: 3,
  status: 'passed', summary: {}, cases_count: 0, cost_usd: 0, error: null, started_by: null, accepted_by: null,
  accepted_at: null, finished_at: null, created_at: '2026-12-18T12:00:00Z', ...extra })

test('names each writer prompt by its network', () => {
  assert.equal(promptLabel('agent_writer_linkedin'), 'LinkedIn writer')
  assert.equal(promptLabel('agent_writer_twitter'), 'X writer')
})

test('says whether the writers have the released version', () => {
  assert.equal(promptState(prompt(3, 3)), 'The writers use v3, the released version.')
  assert.match(promptState(prompt(4, 3)), /released v4; the writers keep v3 until it passes/)
  assert.match(promptState(prompt(4, null)), /keep the built-in prompt/)
})

test('offers an eval only for a held-back version without one', () => {
  assert.equal(canEvaluate(prompt(3, 3), []), false)
  assert.equal(canEvaluate(prompt(4, 3), []), true)
  assert.equal(canEvaluate(prompt(4, 3), [evalOf({ status: 'failed' })]), false)
  assert.equal(canEvaluate(prompt(4, 3), [evalOf({ status: 'errored' })]), true)
})

test('sums up what an eval found', () => {
  const lines = evalFindings(evalOf({ summary: { cases: 6, preference: 0.62,
    candidate: { failed: 0, asked: 0, mean_rank: 0.71 }, baseline: { failed: 1, asked: 0, mean_rank: 0.66 } } }))
  assert.deepEqual(lines, ['6 past briefs replayed with v4 and v3.', "Authors would prefer v4's post 62% of the time.",
    'Judge rank 0.71 against 0.66.', 'No post: 0 briefs against 1.'])
  assert.deepEqual(evalFindings(evalOf({ status: 'failed', summary: { cases: 6, preference: 0.2 } })),
    ['6 past briefs replayed with v4 and v3.'])
  assert.deepEqual(evalFindings(evalOf({ status: 'running', cases_count: 2 })), ['2 briefs replayed so far.'])
  assert.deepEqual(evalFindings(evalOf({ status: 'errored', error: 'Budget used up.' })), ['Budget used up.'])
  assert.equal(anyRunning([evalOf({}), evalOf({ status: 'running' })]), true)
})
