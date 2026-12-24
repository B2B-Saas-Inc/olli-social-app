export type DayMetric = 'impressions' | 'engagement' | 'posts'

export interface DayPost {
  platform: string
  published_at: string | null
  impressions: number
  likes: number
  comments: number
  shares: number
}

export interface Day {
  /** YYYY-MM-DD in the reader's time zone. */
  date: string
  impressions: number
  engagement: number
  posts: number
  networks: { platform: string; impressions: number; engagement: number; posts: number }[]
}

const pad = (n: number) => String(n).padStart(2, '0')
const dayKey = (date: Date) => `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`

/** The first and last day of a period, up to today. */
export function periodRange(period: string, now = new Date()): [Date, Date] {
  const day = (offset: number) => new Date(now.getFullYear(), now.getMonth(), now.getDate() + offset)
  if (period === 'current_month') return [new Date(now.getFullYear(), now.getMonth(), 1), day(0)]
  if (period === 'last_month') return [new Date(now.getFullYear(), now.getMonth() - 1, 1), new Date(now.getFullYear(), now.getMonth(), 0)]
  const length = Number(/^last_(\d+)_days$/.exec(period)?.[1] ?? 30)
  return [day(-length), day(0)]
}

/** What the posts published on each day have earned, with the quiet days kept in. */
export function postsByDay(posts: DayPost[], [start, end]: [Date, Date]): Day[] {
  const days = new Map<string, Day>()
  for (let date = new Date(start); date <= end; date = new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1)) {
    days.set(dayKey(date), { date: dayKey(date), impressions: 0, engagement: 0, posts: 0, networks: [] })
  }
  for (const post of posts) {
    const day = post.published_at ? days.get(dayKey(new Date(post.published_at))) : undefined
    if (!day) continue
    const engagement = post.likes + post.comments + post.shares
    let network = day.networks.find((n) => n.platform === post.platform)
    if (!network) day.networks.push(network = { platform: post.platform, impressions: 0, engagement: 0, posts: 0 })
    for (const total of [day, network]) {
      total.impressions += post.impressions
      total.engagement += engagement
      total.posts += 1
    }
  }
  return [...days.values()]
}

/** How a figure moved against the period before: null when there is nothing to compare with. */
export function change(now: number, before: number | null | undefined): { direction: 'up' | 'down' | 'same'; percent: number } | null {
  if (!before) return null
  const percent = Math.round(Math.abs((now - before) / before) * 100)
  return { direction: percent === 0 ? 'same' : now > before ? 'up' : 'down', percent }
}
