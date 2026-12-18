// How a plan is priced at each billing interval. A plan is offered by the year
// only once it carries a yearly Stripe price.

export type BillingInterval = 'month' | 'year'

// How a price charges for seats, as the API reads it from Stripe. Missing when
// Stripe could not be read.
export interface SeatPricing {
  currency: string
  interval: BillingInterval | null
  included_seats: number | null
  extra_seat_cents: number
}

export interface PricedPlan {
  slug: string
  free: boolean
  price_per_user_dollars: number
  stripe_price_id: string
  annual_stripe_price_id?: string | null
  annual_price_cents?: number | null
  seat_pricing?: Partial<Record<BillingInterval, SeatPricing | null>> | null
}

export function hasYearlyPrice(plan: PricedPlan): boolean {
  return Boolean(plan.annual_stripe_price_id && plan.annual_price_cents)
}

function billsYearly(plan: PricedPlan, interval: BillingInterval | null | undefined): boolean {
  return interval === 'year' && hasYearlyPrice(plan)
}

export function planPrice(plan: PricedPlan, interval?: BillingInterval | null): string {
  if (plan.slug === 'custom') return 'Custom pricing'
  if (plan.free) return 'Free'
  if (billsYearly(plan, interval)) return `$${((plan.annual_price_cents ?? 0) / 100).toLocaleString('en-US')}/year`
  return `$${plan.price_per_user_dollars}/month`
}

function money(cents: number, currency: string): string {
  const whole = cents % 100 === 0
  return new Intl.NumberFormat('en-US', {
    style: 'currency',
    currency: currency.toUpperCase(),
    minimumFractionDigits: whole ? 0 : 2,
    maximumFractionDigits: whole ? 0 : 2,
  }).format(cents / 100)
}

export function planSubtitle(plan: PricedPlan, interval?: BillingInterval | null): string {
  // The custom plan costs nothing in the plan table, so it is matched first.
  if (plan.slug === 'custom') return 'Unlimited team members'
  if (plan.free) return '1 user'
  const pricing = plan.seat_pricing?.[billsYearly(plan, interval) ? 'year' : 'month']
  if (!pricing) return ''
  const included = pricing.included_seats ? `Includes ${pricing.included_seats} users · ` : ''
  const per = pricing.interval ?? (billsYearly(plan, interval) ? 'year' : 'month')
  const each = pricing.included_seats ? 'each additional user' : 'each user'
  return `${included}+${money(pricing.extra_seat_cents, pricing.currency)}/${per} for ${each}`
}

// The price to check out or start a trial with.
export function priceIdFor(plan: PricedPlan, interval: BillingInterval): string {
  return billsYearly(plan, interval) ? (plan.annual_stripe_price_id as string) : plan.stripe_price_id
}
