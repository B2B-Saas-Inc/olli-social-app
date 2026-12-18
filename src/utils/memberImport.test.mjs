// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { filterPeople, formatMoney, importErrorCode, seatReview, skippedSummary } from './memberImport.ts'

const billing = {
  quantity: 5,
  current_quantity: 2,
  included: 3,
  extra_seats: 2,
  added_seats: 3,
  seat_price_cents: 2900,
  currency: 'usd',
  interval: 'month',
  credit_cents: 4950,
  charge_cents: 7850,
  due_today_cents: 2900,
  new_total_cents: 15700,
  renews_at: '2027-01-06T00:00:00Z',
  proration_date: 1797000000,
}

function preview({ seats = {}, billing: bill = null } = {}) {
  return {
    people: { invitable: ['a@acme.test', 'b@acme.test', 'c@acme.test'], skipped: [] },
    seats: { held: 2, adding: 3, needed: 5, cap: 3, included: 3, enough: false, refusal: null, ...seats },
    billing: bill,
  }
}

test('prices the seats over those the plan includes with the figures Stripe gave', () => {
  const review = seatReview(preview({ billing }))

  assert.equal(review.summary, 'Your plan includes 3 seats. Adding 3 people brings you to 5 seats, 2 more than it includes.')
  assert.equal(review.detail, 'Each extra seat costs $29.00 a month.')
  assert.deepEqual(review.lines, [
    { label: 'Credit for the unused part of your current plan', amount: '−$49.50' },
    { label: '5 seats for the rest of this billing period', amount: '$78.50' },
    { label: 'Charged today to the card on file', amount: '$29.00', emphasis: true },
    { label: 'Then each month, from Jan 6', amount: '$157.00' },
  ])
  assert.equal(review.confirmLabel, 'Pay $29.00 and invite 3')
  assert.equal(review.blocked, false)
})

test('names the yearly interval and charges nothing today during a trial', () => {
  const review = seatReview(preview({ billing: { ...billing, interval: 'year', seat_price_cents: 29000, due_today_cents: 0 } }))

  assert.equal(review.detail, 'Each extra seat costs $290.00 a year.')
  assert.equal(review.lines[3].label, 'Then each year, from Jan 6')
  assert.equal(review.confirmLabel, 'Add seats and invite 3')
})

test('says billing does not change while seats are free', () => {
  const review = seatReview(preview({ seats: { adding: 1, needed: 3, enough: true } }))

  assert.equal(review.summary, 'You’ll be using 3 of 3 seats, so billing doesn’t change.')
  assert.deepEqual(review.lines, [])
  assert.equal(review.confirmLabel, 'Invite 1 person')
})

test('says so on a plan without a seat limit', () => {
  assert.equal(seatReview(preview({ seats: { cap: null, enough: true } })).summary,
    'Your plan has no seat limit, so billing doesn’t change.')
})

test('blocks the import with the reason when seats cannot be bought', () => {
  const review = seatReview(preview({ seats: { refusal: 'The Free plan has one seat.' } }))

  assert.equal(review.summary, 'The Free plan has one seat.')
  assert.equal(review.blocked, true)
})

test('blocks an import of people who are all members or invited', () => {
  assert.equal(seatReview(preview({ seats: { adding: 0 } })).blocked, true)
})

test('summarizes who was left out, in a fixed order', () => {
  assert.equal(skippedSummary({ guest: 2, member: 1, bot: 1 }), 'Not shown: 1 already a member, 1 bot or app, 2 guests.')
  assert.equal(skippedSummary({}), '')
})

test('finds people by name or email', () => {
  const people = [
    { email: 'ada@acme.test', name: 'Ada Lovelace', photo_url: null },
    { email: 'grace@acme.test', name: 'Grace Hopper', photo_url: null },
  ]

  assert.deepEqual(filterPeople(people, 'hop').map((p) => p.email), ['grace@acme.test'])
  assert.deepEqual(filterPeople(people, 'ADA@').map((p) => p.email), ['ada@acme.test'])
  assert.equal(filterPeople(people, '  ').length, 2)
})

test('formats money in the subscription currency', () => {
  assert.equal(formatMoney(15700, 'usd'), '$157.00')
  assert.equal(formatMoney(2900, 'eur'), '€29.00')
})

test('reads the API error code', () => {
  assert.equal(importErrorCode({ response: { data: { error: { code: 'QUOTE_CHANGED' } } } }), 'QUOTE_CHANGED')
  assert.equal(importErrorCode(new Error('boom')), null)
})
