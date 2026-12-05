// The billing period picked on the marketing site, carried in the signup link as
// ?billing=month|year. It is kept in localStorage because signing up leaves the
// page (email confirmation, Google) long before the billing page is reached. It
// only preselects the toggle there.

import type { BillingInterval } from './planPricing'

const KEY = 'olli_billing_choice'
const LIFETIME_MS = 30 * 24 * 60 * 60 * 1000

type ChoiceStorage = Pick<Storage, 'getItem' | 'setItem'>

function isInterval(value: unknown): value is BillingInterval {
  return value === 'month' || value === 'year'
}

// Storage can refuse access, and losing the choice must not stop the app.
export function rememberBillingChoice(search: string, storage?: ChoiceStorage, now = Date.now()): void {
  const interval = new URLSearchParams(search).get('billing')
  if (!isInterval(interval)) return
  try {
    ;(storage ?? localStorage).setItem(KEY, JSON.stringify({ interval, at: now }))
  } catch {
    // The billing page falls back to its usual default.
  }
}

export function recalledBillingChoice(storage?: ChoiceStorage, now = Date.now()): BillingInterval | null {
  try {
    const { interval, at } = JSON.parse((storage ?? localStorage).getItem(KEY) ?? 'null') ?? {}
    return isInterval(interval) && now - at < LIFETIME_MS ? interval : null
  } catch {
    return null
  }
}

// The period the billing page starts on. Someone already paying sees what they
// pay; anyone else sees what they last picked on the way in.
export function defaultInterval({ runningPaidPlan, subscribed, remembered }: {
  runningPaidPlan: boolean
  subscribed: BillingInterval | null | undefined
  remembered: BillingInterval | null
}): BillingInterval {
  if (runningPaidPlan) return subscribed ?? 'month'
  return remembered ?? subscribed ?? 'month'
}
