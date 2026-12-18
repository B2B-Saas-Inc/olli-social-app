// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { hasYearlyPrice, planPrice, planSubtitle, priceIdFor } from './planPricing.ts'

const team = {
  slug: 'team',
  free: false,
  price_per_user_dollars: 99,
  stripe_price_id: 'price_month',
  annual_stripe_price_id: 'price_year',
  annual_price_cents: 99000,
  seat_pricing: {
    month: { currency: 'usd', interval: 'month', included_seats: 3, extra_seat_cents: 2900 },
    year: { currency: 'usd', interval: 'year', included_seats: 3, extra_seat_cents: 29000 },
  },
}
const monthlyOnly = {
  ...team,
  annual_stripe_price_id: null,
  annual_price_cents: null,
  seat_pricing: { month: team.seat_pricing.month, year: null },
}

test('shows and sells the yearly price when yearly is chosen', () => {
  assert.equal(planPrice(team, 'year'), '$990/year')
  assert.equal(planSubtitle(team, 'year'), 'Includes 3 users · +$290/year for each additional user')
  assert.equal(priceIdFor(team, 'year'), 'price_year')
})

test('shows and sells the monthly price when monthly is chosen or nothing is', () => {
  assert.equal(planPrice(team, 'month'), '$99/month')
  assert.equal(planPrice(team, null), '$99/month')
  assert.equal(planSubtitle(team), 'Includes 3 users · +$29/month for each additional user')
  assert.equal(priceIdFor(team, 'month'), 'price_month')
})

test('offers nothing yearly for a plan without a yearly price', () => {
  assert.equal(hasYearlyPrice(monthlyOnly), false)
  assert.equal(planPrice(monthlyOnly, 'year'), '$99/month')
  assert.equal(priceIdFor(monthlyOnly, 'year'), 'price_month')
})

test('names the custom and free plans without a price', () => {
  assert.equal(planPrice({ ...team, slug: 'custom', free: true }, 'year'), 'Custom pricing')
  assert.equal(planPrice({ ...monthlyOnly, slug: 'free', free: true }, 'year'), 'Free')
})

test("takes each extra user's price from the plan's Stripe price", () => {
  const raised = { ...team, seat_pricing: { ...team.seat_pricing, month: { ...team.seat_pricing.month, extra_seat_cents: 3450 } } }
  assert.equal(planSubtitle(raised, 'month'), 'Includes 3 users · +$34.50/month for each additional user')
  assert.equal(planSubtitle(monthlyOnly, 'year'), 'Includes 3 users · +$29/month for each additional user')
})

test('names no seat price when Stripe could not be read', () => {
  assert.equal(planSubtitle({ ...team, seat_pricing: null }, 'month'), '')
  assert.equal(planSubtitle({ ...team, seat_pricing: { month: null } }, 'month'), '')
})

test('prices every user of a plan that includes none', () => {
  const perSeat = { ...monthlyOnly, seat_pricing: { month: { currency: 'eur', interval: 'month', included_seats: null, extra_seat_cents: 1200 } } }
  assert.equal(planSubtitle(perSeat), '+€12/month for each user')
})
