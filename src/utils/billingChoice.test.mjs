// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { defaultInterval, recalledBillingChoice, rememberBillingChoice } from './billingChoice.ts'

function memoryStorage() {
  const items = new Map()
  return { getItem: (k) => items.get(k) ?? null, setItem: (k, v) => items.set(k, String(v)) }
}
const DAY = 24 * 60 * 60 * 1000

test('remembers the billing period named in a link', () => {
  const storage = memoryStorage()
  rememberBillingChoice('?billing=year', storage, 0)
  assert.equal(recalledBillingChoice(storage, DAY), 'year')
})

test('a later link replaces the choice, and one without a period keeps it', () => {
  const storage = memoryStorage()
  rememberBillingChoice('?billing=year', storage, 0)
  rememberBillingChoice('?status=success', storage, 1)
  rememberBillingChoice('?billing=weekly', storage, 2)
  assert.equal(recalledBillingChoice(storage, 3), 'year')
  rememberBillingChoice('?billing=month', storage, 4)
  assert.equal(recalledBillingChoice(storage, 5), 'month')
})

test('forgets the choice after 30 days', () => {
  const storage = memoryStorage()
  rememberBillingChoice('?billing=year', storage, 0)
  assert.equal(recalledBillingChoice(storage, 30 * DAY - 1), 'year')
  assert.equal(recalledBillingChoice(storage, 30 * DAY), null)
})

test('ignores stored junk and storage that refuses access', () => {
  const junk = memoryStorage()
  junk.setItem('olli_billing_choice', 'not json')
  assert.equal(recalledBillingChoice(junk, 0), null)
  const refuses = { getItem: () => { throw new Error('denied') }, setItem: () => { throw new Error('denied') } }
  rememberBillingChoice('?billing=year', refuses, 0)
  assert.equal(recalledBillingChoice(refuses, 0), null)
})

test('a running paid plan keeps its own period over a remembered choice', () => {
  assert.equal(defaultInterval({ runningPaidPlan: true, subscribed: 'month', remembered: 'year' }), 'month')
  assert.equal(defaultInterval({ runningPaidPlan: true, subscribed: null, remembered: 'year' }), 'month')
})

test('without a running paid plan the remembered choice comes first', () => {
  assert.equal(defaultInterval({ runningPaidPlan: false, subscribed: null, remembered: 'year' }), 'year')
  assert.equal(defaultInterval({ runningPaidPlan: false, subscribed: 'year', remembered: 'month' }), 'month')
  assert.equal(defaultInterval({ runningPaidPlan: false, subscribed: 'year', remembered: null }), 'year')
  assert.equal(defaultInterval({ runningPaidPlan: false, subscribed: undefined, remembered: null }), 'month')
})
