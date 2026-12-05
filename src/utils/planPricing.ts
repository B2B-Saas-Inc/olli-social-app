// How a plan is priced at each billing interval. A plan is offered by the year
// only once it carries a yearly Stripe price.

export type BillingInterval = 'month' | 'year'

export interface PricedPlan {
  slug: string
  free: boolean
  price_per_user_dollars: number
  stripe_price_id: string
  annual_stripe_price_id?: string | null
  annual_price_cents?: number | null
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

export function planSubtitle(plan: PricedPlan, interval?: BillingInterval | null): string {
  // The custom plan costs nothing in the plan table, so it is matched first.
  if (plan.slug === 'custom') return 'Unlimited team members'
  if (plan.free) return '1 user'
  if (plan.slug !== 'team') return ''
  return billsYearly(plan, interval)
    ? 'Includes 3 users · +$290/year for each additional user'
    : 'Includes 3 users · +$29/month for each additional user'
}

// The price to check out or start a trial with.
export function priceIdFor(plan: PricedPlan, interval: BillingInterval): string {
  return billsYearly(plan, interval) ? (plan.annual_stripe_price_id as string) : plan.stripe_price_id
}
