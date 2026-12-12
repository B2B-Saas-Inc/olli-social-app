// Wording and links for Goals and the Dashboard's Your week (spec 9, 10). The
// server writes each goal's sentence, detail and hint, each action's title and
// reason, and the streak's helper line; these helpers join them into the page's
// own sentences and turn an action's target into an app link.

export type GoalKind = 'publish_posts' | 'join_amplifications' | 'reach_impressions'
export type GoalPeriod = 'week' | 'month'

export const GOAL_KINDS: { value: GoalKind; label: string; noun: string }[] = [
  { value: 'publish_posts', label: 'Publish posts', noun: 'posts' },
  { value: 'join_amplifications', label: 'Join amplification requests', noun: 'requests' },
  { value: 'reach_impressions', label: 'Reach impressions', noun: 'impressions' },
]

/** Impressions goals count a calendar month (spec 9.1). */
export const periodsFor = (kind: GoalKind): GoalPeriod[] => (kind === 'reach_impressions' ? ['month'] : ['week', 'month'])

const LOWER = ['no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten']
const UPPER = ['No', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten']
export const words = (n: number) => (n <= 10 ? LOWER[n] : n.toLocaleString('en-US'))
const Words = (n: number) => (n <= 10 ? UPPER[n] : n.toLocaleString('en-US'))

/** "two days", "one day". */
export const count = (n: number, noun: string) => `${words(n)} ${noun}${n === 1 ? '' : 's'}`

interface GoalLike { met: boolean; days_left: number; period: GoalPeriod }
interface StreakLike { current_weeks: number; this_week_counted: boolean }

/** "Met", "3 days left", "Last day". */
export function goalStatus(goal: GoalLike): string {
  if (goal.met) return 'Met'
  if (goal.days_left <= 0) return 'Last day'
  return `${goal.days_left} day${goal.days_left === 1 ? '' : 's'} left`
}

/** How full a meter is, from 0 to 1. */
export const share = (progress: number, target: number) => (target > 0 ? Math.min(1, Math.max(0, progress / target)) : 0)

function streakClause(streak: StreakLike): string {
  if (streak.current_weeks === 0) return 'You have no streak yet'
  if (streak.current_weeks === 1) return streak.this_week_counted ? 'You have posted this week' : 'You posted last week'
  return `You have posted ${count(streak.current_weeks, 'week')} in a row`
}

/**
 * The Goals page's opening sentence (mock 10): "You have posted two weeks in a
 * row. One of your three goals is met, and the week has three days left."
 */
export function goalsSentence(streak: StreakLike | undefined, goals: GoalLike[], weekDaysLeft: number | null): string {
  const parts: string[] = []
  if (streak) parts.push(`${streakClause(streak)}.`)
  const left = weekDaysLeft == null ? '' : weekDaysLeft <= 0 ? ', and this is the last day of the week' : `, and the week has ${count(weekDaysLeft, 'day')} left`
  if (goals.length === 0) {
    parts.push('Add a goal to track what you want to do each week or month.')
  } else {
    const met = goals.filter((g) => g.met).length
    const total = goals.length === 1 ? 'your goal' : `your ${words(goals.length)} goals`
    const phrase = goals.length === 1
      ? (met ? 'Your goal is met' : 'Your goal is not met yet')
      : met === goals.length ? (goals.length === 2 ? 'Both goals are met' : `All ${words(goals.length)} goals are met`) : `${Words(met)} of ${total} ${met === 1 ? 'is' : 'are'} met`
    parts.push(`${phrase}${left}.`)
  }
  return parts.join(' ')
}

/** Whole days after today until Sunday ends, in the workspace time zone. */
export function weekDaysLeft(now: Date, timeZone?: string): number {
  const day = new Intl.DateTimeFormat('en-US', { weekday: 'short', timeZone }).format(now)
  const index = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].indexOf(day)
  return index < 0 ? 0 : 6 - index
}

/** "Week of Sep 21", from an ISO date (YYYY-MM-DD). */
export function weekOf(startsOn: string): string {
  const [y = 1970, m = 1, d = 1] = startsOn.split('-').map(Number)
  const date = new Date(Date.UTC(y, m - 1, d))
  return `Week of ${date.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' })}`
}

export interface ActionTarget { page: string; params?: Record<string, string> | null }

// The pages an action may open. Anything else falls back to the Dashboard.
const PAGES = new Set(['feed', 'drafts', 'amplification', 'compose', 'campaigns', 'settings', 'goals', 'calendar'])

/** "/feed?tab=approvals" from { page: "feed", params: { tab: "approvals" } }. */
export function actionHref(target: ActionTarget): string {
  const page = PAGES.has(target.page) ? target.page : 'dashboard'
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(target.params ?? {})) if (value != null && value !== '') params.set(key, String(value))
  const query = params.toString()
  return query ? `/${page}?${query}` : `/${page}`
}

interface AttentionLike {
  failed_posts: { platform: string; failed_at: string }[]
  drafts: { count: number }
  open_requests: unknown[]
}

const NETWORK: Record<string, string> = {
  linkedin: 'LinkedIn', twitter: 'X', facebook: 'Facebook', instagram: 'Instagram',
  threads: 'Threads', bluesky: 'Bluesky', youtube: 'YouTube',
}
export const networkName = (platform: string) => NETWORK[platform] ?? platform

/** "today", "yesterday", "two days ago". */
export function daysAgo(iso: string, now: Date): string {
  const days = Math.floor((now.getTime() - new Date(iso).getTime()) / 86_400_000)
  if (days <= 0) return 'today'
  if (days === 1) return 'yesterday'
  return `${words(days)} days ago`
}

/**
 * The Dashboard's opening sentence (mock 1): "One post failed on X two days
 * ago. Three drafts are saved and not scheduled." The Dashboard passes
 * `{ drafts: false }`: drafts live on their own page.
 */
export function attentionSentence(attention: AttentionLike, now: Date, { drafts: withDrafts = true }: { drafts?: boolean } = {}): string {
  const parts: string[] = []
  const failed = attention.failed_posts
  const [only] = failed
  if (failed.length === 1 && only) parts.push(`One post failed on ${networkName(only.platform)} ${daysAgo(only.failed_at, now)}.`)
  else if (failed.length > 1) parts.push(`${Words(failed.length)} posts failed to publish.`)
  const drafts = withDrafts ? attention.drafts.count : 0
  if (drafts === 1) parts.push('One draft is saved and not scheduled.')
  else if (drafts > 1) parts.push(`${Words(drafts)} drafts are saved and not scheduled.`)
  const open = attention.open_requests.length
  if (open === 1) parts.push('One amplification request is waiting for you.')
  else if (open > 1) parts.push(`${Words(open)} amplification requests are waiting for you.`)
  return parts.length ? parts.join(' ') : 'Nothing needs your attention.'
}
