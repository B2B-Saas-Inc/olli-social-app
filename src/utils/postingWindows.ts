// Posting windows on the client (spec 8): reading a window's times, finding the
// window a time falls in, and the 8.5 wording. The server decides; these only
// let the app say so before a post is sent.

export type OutsidePolicy = 'warn' | 'admins_only' | 'block'

export interface PostingWindow {
  id: string
  name: string
  start_minute: number
  end_minute: number
  /** 0 is Monday, 6 is Sunday. */
  days: number[]
  timing_mode: 'fixed_times' | 'spread'
  fixed_times: number[]
  max_posts: number | null
  min_gap_minutes: number | null
  platforms: string[]
  team_id: string | null
  team_name: string | null
  position: number
  sentence: string
  /** Whether the signed-in person may post in it. */
  open_to_you?: boolean
}

export const DAY_SHORT = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']

/** "9 AM", or with minutes "9:30 AM". */
export function clock(minute: number, withMinutes = false): string {
  const hour = Math.floor(minute / 60)
  const min = minute % 60
  const suffix = hour < 12 ? 'AM' : 'PM'
  const shown = hour % 12 === 0 ? 12 : hour % 12
  return withMinutes || min > 0 ? `${shown}:${String(min).padStart(2, '0')} ${suffix}` : `${shown} ${suffix}`
}

/** "09:30" for a time input. */
export function toTimeInput(minute: number): string {
  return `${String(Math.floor(minute / 60)).padStart(2, '0')}:${String(minute % 60).padStart(2, '0')}`
}

/** Minutes after midnight from "09:30", or null. */
export function fromTimeInput(value: string): number | null {
  const match = /^(\d{1,2}):(\d{2})$/.exec(value.trim())
  if (!match) return null
  const hour = Number(match[1])
  const min = Number(match[2])
  return hour < 24 && min < 60 ? hour * 60 + min : null
}

/** The weekday (0 is Monday), date and minute of an instant on the wall clock of a time zone. */
export function wallClock(date: Date, timeZone: string): { weekday: number; minute: number; ymd: string } {
  const parts = Object.fromEntries(
    new Intl.DateTimeFormat('en-US', {
      timeZone, weekday: 'short', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
    }).formatToParts(date).map((part) => [part.type, part.value]),
  )
  return {
    weekday: DAY_SHORT.indexOf(parts.weekday ?? ''),
    minute: Number(parts.hour) * 60 + Number(parts.minute),
    ymd: `${parts.year}-${parts.month}-${parts.day}`,
  }
}

/** Whether a window may take a post to these networks from the signed-in person. */
export function takes(window: PostingWindow, platforms: string[]): boolean {
  return window.open_to_you !== false && platforms.every((platform) => window.platforms.includes(platform))
}

/** The window an instant falls in for these networks, the first-starting one where windows overlap. */
export function windowAt(windows: PostingWindow[], date: Date, timeZone: string, platforms: string[]): PostingWindow | null {
  const { weekday, minute } = wallClock(date, timeZone)
  const ordered = [...windows].sort((a, b) => a.start_minute - b.start_minute || a.position - b.position)
  return ordered.find((w) => takes(w, platforms) && w.days.includes(weekday) && minute >= w.start_minute && minute < w.end_minute) ?? null
}

/**
 * What the app says next to the time picker (spec 8.5) for a time outside every
 * window, and whether the server will refuse it. Null inside a window or with
 * no windows set.
 */
export function outsideNotice(
  windows: PostingWindow[], date: Date, timeZone: string, platforms: string[], policy: OutsidePolicy, isAdmin: boolean,
): { text: string; refused: boolean } | null {
  if (windows.length === 0 || windowAt(windows, date, timeZone, platforms)) return null
  if (policy === 'block') return { text: 'This time is outside your posting windows, and posts cannot be scheduled outside them.', refused: true }
  if (policy === 'admins_only' && !isAdmin) {
    return { text: 'This time is outside your posting windows. Only an admin can schedule a post outside them.', refused: true }
  }
  return { text: 'This time is outside your posting windows. It will still be scheduled.', refused: false }
}

/** "2026-12-07" plus n days. */
export function addDays(ymd: string, days: number): string {
  const [y, m, d] = ymd.split('-').map(Number)
  return new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, (d ?? 1) + days)).toISOString().slice(0, 10)
}

/** The Monday of the week holding this date (0 is Monday, as on the server). */
export function mondayOf(ymd: string): string {
  const [y, m, d] = ymd.split('-').map(Number)
  const weekday = (new Date(Date.UTC(y ?? 1970, (m ?? 1) - 1, d ?? 1)).getUTCDay() + 6) % 7
  return addDays(ymd, -weekday)
}

/** "Dec 7 to 13, 2026", or across months "Dec 28 to Jan 3, 2027". */
export function weekLabel(monday: string): string {
  const fmt = (ymd: string, opts: Intl.DateTimeFormatOptions) =>
    new Intl.DateTimeFormat('en-US', { timeZone: 'UTC', ...opts }).format(new Date(`${ymd}T12:00:00Z`))
  const sunday = addDays(monday, 6)
  const sameMonth = monday.slice(0, 7) === sunday.slice(0, 7)
  return `${fmt(monday, { month: 'short', day: 'numeric' })} to ${fmt(sunday, sameMonth ? { day: 'numeric' } : { month: 'short', day: 'numeric' })}, ${sunday.slice(0, 4)}`
}

/** "Mon, Dec 21, 2026". */
export function dayLabel(ymd: string): string {
  return new Intl.DateTimeFormat('en-US', { timeZone: 'UTC', weekday: 'short', month: 'short', day: 'numeric', year: 'numeric' }).format(new Date(`${ymd}T12:00:00Z`))
}

/** Whether an instant falls inside any window at all, whoever posts it. */
export function insideAny(windows: PostingWindow[], date: Date, timeZone: string): boolean {
  const { weekday, minute } = wallClock(date, timeZone)
  return windows.some((w) => w.days.includes(weekday) && minute >= w.start_minute && minute < w.end_minute)
}

/** The hours the week grid shows: 8 AM to 7 PM, widened to fit every window and post. */
export function gridHours(windows: PostingWindow[], minutes: number[]): { from: number; to: number } {
  const starts = [...windows.map((w) => w.start_minute), ...minutes]
  const ends = [...windows.map((w) => w.end_minute), ...minutes.map((m) => m + 60)]
  return {
    from: Math.max(0, Math.min(8, ...starts.map((m) => Math.floor(m / 60)))),
    to: Math.min(24, Math.max(19, ...ends.map((m) => Math.ceil(m / 60)))),
  }
}

const WORDS = ['No', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten']
const count = (n: number) => WORDS[n] ?? String(n)

/** When the next slot is, said from today: "today at 2:15 PM", "Friday at 9:30 AM", "Mon, Dec 21 at 9:30 AM". */
export function slotWhen(at: Date, now: Date, timeZone: string): string {
  const today = wallClock(now, timeZone).ymd
  const day = wallClock(at, timeZone).ymd
  const time = new Intl.DateTimeFormat('en-US', { timeZone, hour: 'numeric', minute: '2-digit' }).format(at)
  if (day === today) return `today at ${time}`
  if (day === addDays(today, 1)) return `tomorrow at ${time}`
  const inWeek = day < addDays(today, 7)
  const label = new Intl.DateTimeFormat('en-US', inWeek ? { timeZone, weekday: 'long' } : { timeZone, weekday: 'short', month: 'short', day: 'numeric' }).format(at)
  return `${label} at ${time}`
}

/** Spec 8.2's state sentence above the week. */
export function stateSentence(windowCount: number, scheduledThisWeek: number, next: Date | null, now: Date, timeZone: string): string {
  if (windowCount === 0) return 'No posting windows are set, so a post can go out at any time.'
  const windows = `${count(windowCount)} posting ${windowCount === 1 ? 'window is' : 'windows are'} set.`
  const posts = `${count(scheduledThisWeek)} ${scheduledThisWeek === 1 ? 'post is' : 'posts are'} scheduled this week.`
  const slot = next ? `The next open slot is ${slotWhen(next, now, timeZone)}.` : 'There is no open slot in the next four weeks.'
  return `${windows} ${posts} ${slot}`
}

/** "9:30 AM, 11:00 AM" or "09:30, 13:45" into minutes; null when any part cannot be read. */
export function parseTimes(text: string): number[] | null {
  const parts = text.split(/[,;]/).map((p) => p.trim()).filter(Boolean)
  const minutes: number[] = []
  for (const part of parts) {
    const match = /^(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$/i.exec(part)
    if (!match) return null
    let hour = Number(match[1])
    const min = Number(match[2] ?? 0)
    const half = match[3]?.toLowerCase()
    if (min > 59 || hour > 23 || (half && (hour < 1 || hour > 12))) return null
    if (half === 'pm' && hour < 12) hour += 12
    if (half === 'am' && hour === 12) hour = 0
    minutes.push(hour * 60 + min)
  }
  return [...new Set(minutes)].sort((a, b) => a - b)
}

export interface WindowDraft {
  id?: string
  name: string
  start_minute: number
  end_minute: number
  days: number[]
  timing_mode: 'fixed_times' | 'spread'
  fixed_times: number[]
  platforms: string[]
}

/**
 * Spec 8.3's inline warnings for the window being edited, in the server's
 * words. Only the first one blocks save.
 */
export function draftWarnings(draft: WindowDraft, others: PostingWindow[]): { message: string; blocking: boolean }[] {
  if (draft.end_minute <= draft.start_minute) return [{ message: 'The end time is not after the start time.', blocking: true }]
  const list = others
    .filter((o) => o.id !== draft.id && o.days.some((d) => draft.days.includes(d)) && o.start_minute < draft.end_minute && draft.start_minute < o.end_minute)
    .map((o) => ({ message: `This overlaps ${o.name}. Where two windows overlap, the one that starts first takes the post.`, blocking: false }))
  if (draft.timing_mode === 'fixed_times' && draft.fixed_times.some((t) => t < draft.start_minute || t >= draft.end_minute)) {
    list.push({ message: 'A set time falls outside these hours and is ignored.', blocking: false })
  }
  if (draft.platforms.length === 0) list.push({ message: 'No network can post in this window yet.', blocking: false })
  if (draft.days.length === 0) list.push({ message: 'This window is not on any day, so it offers no slots.', blocking: false })
  return list
}
