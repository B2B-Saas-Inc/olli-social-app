import { test } from 'node:test'
import assert from 'node:assert/strict'
import { monthlyAiUsage } from './monthlyAiUsage.ts'

const plan = (limit, requests = 3, tokens = 1250) => ({
  features: { max_ai_requests_per_month: limit },
  usage: { ai_requests_this_month: requests, ai_tokens_this_month: tokens },
})

test('measures the request allowance, not a fictional token allowance', () => {
  assert.deepEqual(monthlyAiUsage(plan(12)), { requests: 3, tokens: 1250, limit: 12, percent: 25 })
  assert.equal(monthlyAiUsage(plan(2)).percent, 100)
  assert.equal(monthlyAiUsage(plan(12, 0, 0)).percent, 0)
})

test('distinguishes missing data, unlimited requests and a zero-request allowance', () => {
  assert.equal(monthlyAiUsage(undefined), null)
  assert.equal(monthlyAiUsage({ data: { total_tokens: 1250 } }), null)
  assert.equal(monthlyAiUsage(plan(undefined)), null)
  assert.deepEqual(monthlyAiUsage(plan(null)), { requests: 3, tokens: 1250, limit: null, percent: null })
  assert.deepEqual(monthlyAiUsage(plan(0)), { requests: 3, tokens: 1250, limit: 0, percent: null })
})
