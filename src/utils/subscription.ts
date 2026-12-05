// What the web app knows about a workspace the API refuses with
// 402 { code: 'subscription_required' } (app/controllers/concerns/billable.rb).

// Billing is a tab of Settings. /billing still redirects there.
export const BILLING_PATH = '/settings?tab=billing'

export function isSubscriptionRequiredError(error: unknown): boolean {
  const response = (error as { response?: { status?: number; data?: { code?: unknown } } })?.response
  return response?.status === 402 && response.data?.code === 'subscription_required'
}

export function workspaceRefFromUrl(url: string | undefined): string | null {
  return url?.match(/\/workspaces\/([^/?#]+)\//)?.[1] ?? null
}

// Whether a checkout has taken effect. The API's 402, not this, is what decides
// that a workspace is refused.
export function isSubscriptionCurrent(
  billing: { subscription_status: string | null; trial_ends_at: string | null } | undefined
): boolean {
  if (!billing) return false
  const { subscription_status: status, trial_ends_at: trialEndsAt } = billing
  if (status === null || status === 'active') return true
  return status === 'trialing' && !!trialEndsAt && new Date(trialEndsAt).getTime() > Date.now()
}

// Stripe is still owed an invoice on these, so the billing portal fixes them and
// a new checkout would leave two subscriptions. The API refuses `unpaid`, where
// retries are over, and lets `past_due` through while they run.
export function needsPaymentUpdate(status: string | null | undefined): boolean {
  return status === 'past_due' || status === 'unpaid'
}

// Stripe cannot revive these, so the workspace has to check out again.
export function needsNewSubscription(status: string | null | undefined): boolean {
  return status === 'canceled' || status === 'incomplete'
}

export function subscriptionProblem(status: string | null | undefined): { title: string; adminHelp: string } {
  switch (status) {
    case 'past_due':
    case 'unpaid':
      return {
        title: 'Your last payment failed',
        adminHelp: 'Update your payment method in the Stripe billing portal to restore access.',
      }
    case 'canceled':
      return {
        title: 'Your subscription was canceled',
        adminHelp: 'Start a new subscription from Billing to restore access.',
      }
    case 'incomplete':
      return {
        title: 'Your subscription payment was not completed',
        adminHelp: 'Start a new subscription from Billing to restore access.',
      }
    case 'trialing':
      return {
        title: 'Your free trial has ended',
        adminHelp: 'Go to Billing to add a payment method or subscribe.',
      }
    default:
      return {
        title: 'This workspace needs an active subscription',
        adminHelp: 'Go to Billing to restore access.',
      }
  }
}
