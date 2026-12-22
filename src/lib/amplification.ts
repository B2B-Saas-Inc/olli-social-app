// What the Amplification page shows for one-click actions. No imports, so
// `npm test` can load it directly.

export type AmplificationKind = 'repost' | 'like' | 'comment'
export type AmplificationStatus =
  | 'pending' | 'sending' | 'verified' | 'failed' | 'unconfirmed' | 'self_reported'

export interface AmplificationActionRecord {
  id: string
  platform: string
  kind: AmplificationKind | 'share'
  status: AmplificationStatus
  proof_id: string | null
  error_message: string | null
  source: 'web' | 'slack'
  verified_at: string | null
  created_at: string | null
}

export interface AmplificationOptionAction {
  kind: AmplificationKind
  available: boolean
  reason: string | null
  fix_in_settings?: boolean
}

export interface AmplificationOption {
  platform: string
  url: string | null
  name: string | null
  account: { id: string; name: string | null; handle: string | null } | null
  actions: AmplificationOptionAction[]
  self_report: boolean
}

export interface AmplificationMetrics {
  impressions?: number
  likes?: number
  comments?: number
  shares?: number
  by_network?: Record<string, { impressions?: number; likes?: number; comments?: number; shares?: number }>
  synced_at?: string
}

export const NETWORK_NAMES: Record<string, string> = {
  linkedin: 'LinkedIn',
  twitter: 'X',
  threads: 'Threads',
  bluesky: 'Bluesky',
  facebook: 'Facebook',
  instagram: 'Instagram',
  reddit: 'Reddit',
}

export function networkName(platform: string): string {
  return NETWORK_NAMES[platform] ?? platform
}

export function actionLabel(kind: AmplificationKind, platform: string): string {
  if (kind === 'repost') return platform === 'linkedin' ? 'Reshare as me' : 'Repost'
  return kind === 'like' ? 'Like' : 'Comment'
}

// The member's latest attempt at this action on this network, if any.
export function latestAction(
  actions: AmplificationActionRecord[] | undefined,
  platform: string,
  kind: AmplificationKind | 'share',
): AmplificationActionRecord | undefined {
  return (actions ?? [])
    .filter((a) => a.platform === platform && a.kind === kind)
    .sort((a, b) => (b.created_at ?? '').localeCompare(a.created_at ?? ''))[0]
}

export function isInFlight(action: AmplificationActionRecord | undefined): boolean {
  return action?.status === 'pending' || action?.status === 'sending'
}

// True while any of the member's actions waits for its network, so the page
// keeps checking until each one is confirmed or fails.
export function anyInFlight(posts: Array<{ my_actions?: AmplificationActionRecord[] }> | undefined): boolean {
  return (posts ?? []).some((p) => (p.my_actions ?? []).some(isInFlight))
}

// One line under a button, or null when there is nothing to say.
export function actionStatusText(action: AmplificationActionRecord | undefined): string | null {
  if (!action) return null
  const network = networkName(action.platform)
  switch (action.status) {
    case 'pending':
    case 'sending':
      return `Sending to ${network}…`
    case 'verified':
      return `Done. ${network} confirmed it.`
    case 'failed':
      return action.error_message || `${network} refused it. Nothing was posted.`
    case 'unconfirmed':
      return `${network} did not answer. Check your profile before trying again.`
    case 'self_reported':
      return 'Self-reported'
  }
}

// Whether a button can be pressed. A refused or failed action can be tried
// again; one that went through, or may have, cannot.
export function canPress(option: AmplificationOptionAction, action: AmplificationActionRecord | undefined): boolean {
  if (!option.available) return false
  if (!action) return true
  return action.status === 'failed'
}

export function selfReported(actions: AmplificationActionRecord[] | undefined, platform: string): boolean {
  return latestAction(actions, platform, 'share')?.status === 'self_reported'
}

export type Verification = 'verified' | 'self_reported' | 'pending'

export function verificationLabel(v: Verification | undefined): string {
  if (v === 'verified') return 'Verified'
  if (v === 'self_reported') return 'Self-reported'
  return 'Joined'
}

// Totals to show on a card, largest reach first; zero counts are kept so a
// synced post that nobody engaged with still reads as synced.
export function metricEntries(metrics: AmplificationMetrics | Record<string, unknown> | null | undefined):
  Array<{ key: 'impressions' | 'likes' | 'comments' | 'shares'; value: number }> {
  const m = (metrics ?? {}) as Record<string, unknown>
  return (['impressions', 'likes', 'comments', 'shares'] as const)
    .filter((key) => typeof m[key] === 'number')
    .map((key) => ({ key, value: m[key] as number }))
}

export const COMMENT_LIMITS: Record<string, number> = { bluesky: 300, linkedin: 1250 }

export function commentLimit(platform: string): number {
  return COMMENT_LIMITS[platform] ?? 1250
}
