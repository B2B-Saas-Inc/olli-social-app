// The sentence of live state under each redesigned tab's title (spec 4.4).
// Numbers up to twelve are written as words.

const WORDS = ['no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve']

export function inWords(n: number): string {
  return n >= 0 && n <= 12 && Number.isInteger(n) ? WORDS[n] : n.toLocaleString('en-US')
}

const capital = (text: string) => text.charAt(0).toUpperCase() + text.slice(1)

/** "one draft", "three drafts", "no drafts". */
export function counted(n: number, singular: string, plural = `${singular}s`): string {
  return `${inWords(n)} ${n === 1 ? singular : plural}`
}

/** "A", "A and B", "A, B and C". */
export function joinWords(words: string[]): string {
  if (words.length <= 1) return words[0] ?? ''
  return `${words.slice(0, -1).join(', ')} and ${words[words.length - 1]}`
}

export function campaignsSentence(total: number, active: number): string {
  if (total === 0) return 'No campaigns yet.'
  if (total === 1) return active === 1 ? 'One campaign, and it is active.' : 'One campaign, and it is not active.'
  if (active === total) return `${capital(counted(total, 'campaign'))}, all active.`
  if (active === 0) return `${capital(counted(total, 'campaign'))}. None is active.`
  return `${capital(counted(total, 'campaign'))}. ${capital(inWords(active))} ${active === 1 ? 'is' : 'are'} active.`
}

export function draftsSentence(total: number, scheduled: number): string {
  if (total === 0) return 'No drafts yet.'
  const first = `${capital(counted(total, 'draft'))}.`
  if (scheduled === 0) return `${first} ${total === 1 ? 'It has no publish time.' : 'None has a publish time.'}`
  if (scheduled === total) return `${first} ${total === 1 ? 'It has a publish time.' : 'All have a publish time.'}`
  return `${first} ${capital(inWords(scheduled))} ${scheduled === 1 ? 'has' : 'have'} a publish time.`
}

/** open: requests still open; unjoined: open requests nobody has joined. */
export function amplificationSentence(open: number, unjoined: number): string {
  if (open === 0) return 'No requests are open.'
  const first = open === 1 ? 'One request is open.' : `${capital(inWords(open))} requests are open.`
  if (unjoined === 0) return `${first} ${open === 1 ? 'People have joined it.' : 'Each has someone on it.'}`
  if (open === 1) return `${first} Nobody has joined it yet.`
  if (unjoined === open) return `${first} Nobody has joined them yet.`
  return `${first} ${capital(inWords(unjoined))} ${unjoined === 1 ? 'has' : 'have'} nobody on ${unjoined === 1 ? 'it' : 'them'} yet.`
}

export type LeaderboardPeriod = 'current_week' | 'current_month' | 'all_time'

const PERIOD_PHRASE: Record<LeaderboardPeriod, string> = {
  current_week: 'this week',
  current_month: 'this month',
  all_time: 'so far',
}

const PREVIOUS_PHRASE: Record<LeaderboardPeriod, string | null> = {
  current_week: 'last week',
  current_month: 'last month',
  all_time: null,
}

export function leaderboardSentence(scored: number, period: LeaderboardPeriod): string {
  const when = PERIOD_PHRASE[period]
  if (scored === 0) return `Nobody has scored ${when} yet.`
  return `${capital(counted(scored, 'member'))} ${scored === 1 ? 'has' : 'have'} scored ${when}.`
}

/** The line beside the person's own rank. */
export function rankLine(score: number, trend: 'up' | 'down' | 'same', period: LeaderboardPeriod): string {
  const first = `Your rank, with ${score.toLocaleString('en-US')} ${score === 1 ? 'point' : 'points'}.`
  const previous = PREVIOUS_PHRASE[period]
  if (!previous) return first
  if (trend === 'up') return `${first} Up on ${previous}.`
  if (trend === 'down') return `${first} Down on ${previous}.`
  return `${first} The same as ${previous}.`
}

interface NetworkReading { name: string; impressions: number | null }

/** Which network carried most of the reach, and which have no readings. */
export function analyticsSentence(networks: NetworkReading[], total: number): string {
  const read = networks.filter((n) => n.impressions != null && n.impressions > 0).sort((a, b) => (b.impressions ?? 0) - (a.impressions ?? 0))
  const unread = networks.filter((n) => n.impressions == null).map((n) => n.name)
  let first: string
  if (read.length === 0 || total === 0) first = 'No impressions or views in this period yet.'
  else if (read.length === 1) first = `${read[0].name} carried all ${total.toLocaleString('en-US')} impressions and views.`
  else first = `${read[0].name} carried ${(read[0].impressions ?? 0).toLocaleString('en-US')} of ${total.toLocaleString('en-US')} impressions and views.`
  if (unread.length === 0) return first
  return `${first} ${joinWords(unread)} ${unread.length === 1 ? 'has' : 'have'} no readings yet.`
}

const PERIOD_WORDS: Record<string, string> = {
  last_7_days: 'in the last 7 days',
  last_30_days: 'in the last 30 days',
  current_month: 'this month',
  last_month: 'last month',
  last_90_days: 'in the last 90 days',
}

/** "in the last 30 days", for the line beside the leading figure. */
export function periodPhrase(period: string): string {
  return PERIOD_WORDS[period] ?? 'in this period'
}

/** The asset count with its kinds as a phrase, in place of a pie chart (spec 5.5). */
export function assetPhrase(byType: Record<string, number>): string {
  const kinds = Object.entries(byType ?? {})
    .filter(([, n]) => n > 0)
    .sort((a, b) => b[1] - a[1])
    .map(([type, n]) => counted(n, type.replace(/_/g, ' ')))
  return kinds.length ? joinWords(kinds) : 'none yet'
}

interface GroupablePost {
  content_preview: string
  published_at: string | null
  impressions: number
  likes: number
  comments: number
  shares: number
}

export interface PostGroup<T extends GroupablePost> {
  key: string
  text: string
  published_at: string | null
  posts: T[]
  /** Sums over the posts that have a reading; null when none has. */
  totals: { impressions: number; likes: number; comments: number; shares: number; rate: number } | null
}

/**
 * One post sent to several networks becomes one group, with a line per network,
 * so its LinkedIn and X readings can be compared (spec 5.5). isRead says whether
 * a post's numbers were ever read; unread posts are left out of the totals.
 */
export function groupPosts<T extends GroupablePost>(posts: T[], isRead: (post: T) => boolean): PostGroup<T>[] {
  const groups = new Map<string, PostGroup<T>>()
  for (const post of posts) {
    const key = post.content_preview.trim().replace(/\s+/g, ' ').toLowerCase()
    const group = groups.get(key) ?? { key, text: post.content_preview.trim(), published_at: post.published_at, posts: [], totals: null }
    group.posts.push(post)
    if (post.published_at && (!group.published_at || post.published_at < group.published_at)) group.published_at = post.published_at
    groups.set(key, group)
  }
  for (const group of groups.values()) {
    const read = group.posts.filter(isRead)
    group.posts.sort((a, b) => b.impressions - a.impressions)
    if (read.length === 0) continue
    const sum = (k: 'impressions' | 'likes' | 'comments' | 'shares') => read.reduce((n, p) => n + p[k], 0)
    const impressions = sum('impressions')
    const engagement = sum('likes') + sum('comments') + sum('shares')
    group.totals = {
      impressions,
      likes: sum('likes'),
      comments: sum('comments'),
      shares: sum('shares'),
      rate: impressions > 0 ? (engagement / impressions) * 100 : 0,
    }
  }
  return [...groups.values()].sort((a, b) => (b.totals?.impressions ?? -1) - (a.totals?.impressions ?? -1))
}

/** The AI usage meter as one line of text (spec 5.3). */
export function aiUsageLine(usage: { requests: number; tokens: number; limit: number | null } | null): string | null {
  if (!usage) return null
  const tokens = `${usage.tokens.toLocaleString('en-US')} ${usage.tokens === 1 ? 'token' : 'tokens'}`
  if (usage.limit === null) return `AI this month: ${usage.requests.toLocaleString('en-US')} requests, ${tokens}. Your plan has no request limit.`
  return `AI this month: ${usage.requests.toLocaleString('en-US')} of ${usage.limit.toLocaleString('en-US')} requests, ${tokens}.`
}

/** Compose's state sentence: where the draft stands. */
export function composeSentence(status: 'unsaved' | 'saving' | 'saved' | 'failed', started: boolean): string {
  if (status === 'saving') return 'Saving the draft…'
  if (status === 'saved') return 'Draft saved. Changes save as you type.'
  if (status === 'failed') return 'The latest changes were not saved. Save the draft again.'
  return started ? 'Not saved yet. Save it as a draft to keep it.' : "Write once, then adjust each network's version."
}
