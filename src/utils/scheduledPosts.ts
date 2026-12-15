import { addDays, wallClock } from './postingWindows.ts'

// The Dashboard's Scheduled feed: upcoming posts in date order, grouped by day
// on the wall clock of the workspace's time zone.

export interface ScheduledLike {
  id: string
  status: string
  scheduled_for: string
}

export interface DayGroup<T> {
  /** The day in the workspace's zone, as 2026-12-15. */
  ymd: string
  /** "Today", "Tomorrow" or "Mon, Dec 15". */
  heading: string
  events: T[]
}

/** "Today", "Tomorrow", else "Mon, Dec 15" (with the year when it is not this year). */
export function dayHeading(ymd: string, todayYmd: string): string {
  if (ymd === todayYmd) return 'Today'
  if (ymd === addDays(todayYmd, 1)) return 'Tomorrow'
  const [y, m, d] = ymd.split('-').map(Number)
  const date = new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1, 12))
  const sameYear = ymd.slice(0, 4) === todayYmd.slice(0, 4)
  return date.toLocaleDateString('en-US', { timeZone: 'UTC', weekday: 'short', month: 'short', day: 'numeric', ...(sameYear ? {} : { year: 'numeric' }) })
}

/** "9:30 AM" on the wall clock of the zone. */
export function timeLabel(iso: string, timeZone: string): string {
  return new Date(iso).toLocaleTimeString('en-US', { timeZone, hour: 'numeric', minute: '2-digit' })
}

/**
 * The next `limit` scheduled posts, earliest first, grouped under day headings.
 * Posts that are not scheduled, or whose time has passed, are left out.
 */
export function upcomingByDay<T extends ScheduledLike>(events: T[], now: Date, timeZone: string, limit = 10): DayGroup<T>[] {
  const upcoming = events
    .filter((event) => event.status === 'scheduled' && new Date(event.scheduled_for).getTime() > now.getTime())
    .sort((a, b) => new Date(a.scheduled_for).getTime() - new Date(b.scheduled_for).getTime())
    .slice(0, limit)
  const today = wallClock(now, timeZone).ymd
  const groups: DayGroup<T>[] = []
  for (const event of upcoming) {
    const ymd = wallClock(new Date(event.scheduled_for), timeZone).ymd
    const last = groups[groups.length - 1]
    if (last && last.ymd === ymd) last.events.push(event)
    else groups.push({ ymd, heading: dayHeading(ymd, today), events: [event] })
  }
  return groups
}
