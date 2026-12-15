import { test } from 'node:test'
import assert from 'node:assert/strict'
import { periodChange } from './periodChange.ts'

test('gives the real and the relative change for a rise', () => {
  assert.deepEqual(periodChange(445, 325, 'the previous 30 days'), {
    direction: 'up',
    amount: '+120',
    percent: '+37%',
    sentence: 'Up 120, 37%, on the previous 30 days',
  })
})

test('signs a fall with a true minus and keeps thousands readable', () => {
  const change = periodChange(9, 12)
  assert.equal(change.direction, 'down')
  assert.equal(change.amount, '−3')
  assert.equal(change.percent, '−25%')
  assert.equal(periodChange(3_400, 2_000).amount, '+1,400')
})

test('says "New" with no percentage when the previous period had none', () => {
  assert.deepEqual(periodChange(6, 0, 'the previous 30 days'), {
    direction: 'up',
    amount: '+6',
    percent: 'New',
    sentence: 'Up 6 on the previous 30 days, which had none',
  })
})

test('shows no change, and no percentage when both periods are zero', () => {
  assert.deepEqual(periodChange(0, 0), { direction: 'flat', amount: '0', percent: null, sentence: 'No change on the previous period' })
  assert.equal(periodChange(4, 4).percent, '0%')
})

test('says under one percent rather than rounding a real change to zero', () => {
  assert.equal(periodChange(1_001, 1_000).percent, '+<1%')
  assert.equal(periodChange(999, 1_000).percent, '−<1%')
})

test('leaves a card without a comparison when either value is unknown', () => {
  assert.equal(periodChange(3, null), null)
  assert.equal(periodChange(3, undefined), null)
  assert.equal(periodChange(undefined, 3), null)
})
