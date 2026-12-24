import type { PlannedPost, PlannedPostState, WeeklyPlan } from '../api/weeklyPlan'

const STATE_LABELS: Record<PlannedPostState, string> = {
  writing: 'Writing',
  waiting: 'Waiting for you',
  approved: 'Approved',
  turned_down: 'Turned down',
  drafted: 'In Drafts',
  needs_detail: 'Needs a detail',
  removed: 'Deleted',
  not_written: 'Not written',
}

export function postStateLabel(state: PlannedPostState): string {
  return STATE_LABELS[state] ?? state
}

/** Whether the plan, or one of its posts, is still being worked on. */
export function planInProgress(plan: WeeklyPlan | null | undefined): boolean {
  if (!plan) return false
  if (plan.status === 'queued' || plan.status === 'running') return true
  return plan.posts.some((post) => post.state === 'writing')
}

/** "Dec 21" for an ISO date, read as a calendar day. */
export function weekLabel(isoDate: string): string {
  const [year = 1970, month = 1, day = 1] = isoDate.split('-').map(Number)
  return new Date(Date.UTC(year, month - 1, day)).toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' })
}

/** The posts still in the plan: ones the reader turned down or deleted leave it. */
export function openPosts(plan: WeeklyPlan): PlannedPost[] {
  return plan.posts.filter((post) => post.state !== 'turned_down' && post.state !== 'removed')
}

/** One sentence on where the plan stands. */
export function planHeadline(plan: WeeklyPlan, thisWeek: string): string {
  const week = plan.week_of === thisWeek ? 'This week' : `The week of ${weekLabel(plan.week_of)}`
  if (plan.status === 'queued' || plan.status === 'running') return 'Olli is planning your week…'
  if (plan.skipped) return `${week}: ${plan.skipped}`
  if (plan.status !== 'succeeded') return `${week}: ${plan.error ?? 'Olli couldn\'t plan it.'}`
  if (plan.posts.length === 0) return `${week}: Olli found nothing new to plan.`
  const count = openPosts(plan).length
  if (count === 0) return `${week}: nothing left in the plan. You turned down or deleted every post.`
  return `${week}: ${count === 1 ? 'one post' : `${count} posts`} planned.`
}

/** "Mon, Dec 28, 6:00 AM" in the reader's time zone. */
export function nextPlanLabel(isoTime: string, timeZone?: string): string {
  return new Date(isoTime).toLocaleString('en-US', {
    weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit', timeZone,
  })
}

const ANGLE_LABELS: Record<string, string> = {
  story: 'Story',
  lesson: 'Lesson',
  opinion: 'Opinion',
  how_to: 'How-to',
  behind_the_scenes: 'Behind the scenes',
  news: 'News',
}

/** "How-to" for a planner angle; an unknown one reads as plain words. */
export function angleLabel(angle: string): string {
  if (ANGLE_LABELS[angle]) return ANGLE_LABELS[angle]
  const words = angle.replace(/_/g, ' ').trim()
  return words.charAt(0).toUpperCase() + words.slice(1)
}

export type PostTone = 'info' | 'warning' | 'positive' | 'negative' | 'neutral'

const STATE_TONES: Record<PlannedPostState, PostTone> = {
  writing: 'info',
  waiting: 'warning',
  approved: 'positive',
  turned_down: 'negative',
  drafted: 'neutral',
  needs_detail: 'warning',
  removed: 'neutral',
  not_written: 'negative',
}

/** The colour family a post's status chip is drawn in. */
export function postStateTone(state: PlannedPostState): PostTone {
  return STATE_TONES[state] ?? 'neutral'
}

/** "Dec 21 – 27", or "Dec 28 – Jan 3" across a month, for the week starting on an ISO Monday. */
export function weekRangeLabel(isoMonday: string): string {
  const [year = 1970, month = 1, day = 1] = isoMonday.split('-').map(Number)
  const end = new Date(Date.UTC(year, month - 1, day + 6))
  const start = weekLabel(isoMonday)
  const sameMonth = end.getUTCMonth() === month - 1
  const finish = sameMonth ? String(end.getUTCDate()) : weekLabel(end.toISOString().slice(0, 10))
  return `${start} – ${finish}`
}
