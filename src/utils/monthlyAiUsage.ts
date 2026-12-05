import type { PlanFeaturesResponse } from '@/types'

export function monthlyAiUsage(plan: PlanFeaturesResponse | undefined) {
  const requests = plan?.usage?.ai_requests_this_month
  const tokens = plan?.usage?.ai_tokens_this_month
  const limit = plan?.features?.max_ai_requests_per_month
  if (typeof requests !== 'number' || typeof tokens !== 'number' || limit === undefined) return null

  return { requests, tokens, limit, percent: limit !== null && limit > 0 ? Math.min(100, Math.round(100 * requests / limit)) : null }
}
