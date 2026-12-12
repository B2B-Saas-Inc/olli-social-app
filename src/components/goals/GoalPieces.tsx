import { Link } from 'react-router-dom'
import type { Goal, NextAction, Streak } from '@/api/goals'
import { Button } from '@/components/ui/button'
import { trackEvent } from '@/lib/posthog'
import { cn } from '@/lib/utils'
import { actionHref, goalStatus, share, weekOf } from '@/utils/goals'

/** A plain meter: the brand fill over a quiet track. */
export function Meter({ progress, target, label, className }: { progress: number; target: number; label: string; className?: string }) {
  return (
    <div role="meter" aria-label={label} aria-valuemin={0} aria-valuemax={target} aria-valuenow={Math.min(progress, target)}
      className={cn('h-1 w-full overflow-hidden rounded-full bg-border-default', className)}>
      <div className="h-full rounded-full bg-fill-brand" style={{ width: `${share(progress, target) * 100}%` }} />
    </div>
  )
}

const fraction = (goal: Goal) => (
  <><span className="font-semibold text-text-primary">{goal.progress.toLocaleString()}</span> of {goal.target.toLocaleString()}</>
)

/** One goal on the Goals page (spec 9.1): sentence, meter, "2 of 2", Met or days left, and what counted. */
export function GoalRow({ goal, onRemove }: { goal: Goal; onRemove?: (goal: Goal) => void }) {
  return (
    <li className="flex flex-wrap items-start justify-between gap-x-6 gap-y-2 py-4">
      <div className="min-w-0 flex-1 basis-64">
        <p className="font-semibold text-text-primary">{goal.sentence}</p>
        <Meter progress={goal.progress} target={goal.target} label={`${goal.sentence}: ${goal.progress} of ${goal.target}`} className="my-2 max-w-[360px]" />
        <p className="text-sm text-text-secondary">{goal.hint || goal.detail}</p>
      </div>
      <div className="text-end text-sm text-text-secondary">
        <p className="text-base">{fraction(goal)}</p>
        <p className={cn('mt-1', goal.met && 'text-status-positive-text')}>
          {goal.met && <span aria-hidden className="me-1.5 inline-block h-2 w-2 rounded-full bg-status-positive-fill align-middle" />}
          {goalStatus(goal)}
        </p>
        {onRemove && (
          <button type="button" onClick={() => onRemove(goal)}
            className="mt-1 text-sm text-text-secondary underline-offset-4 hover:text-text-primary hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus-ring">
            Remove<span className="sr-only"> {goal.sentence}</span>
          </button>
        )}
      </div>
    </li>
  )
}

/** A goal in the Dashboard's Your week: the sentence, "2 of 2" and the meter. */
export function CompactGoal({ goal }: { goal: Goal }) {
  return (
    <li className="py-3">
      <div className="flex items-baseline justify-between gap-3 text-sm text-text-primary">
        <span>{goal.sentence}</span>
        <span className="shrink-0 text-text-secondary">{goal.progress.toLocaleString()} of {goal.target.toLocaleString()}</span>
      </div>
      <Meter progress={goal.progress} target={goal.target} label={`${goal.sentence}: ${goal.progress} of ${goal.target}`} className="mt-2" />
    </li>
  )
}

/** Twelve squares, oldest first; filled is a week with a post (spec 9.2). */
export function StreakStrip({ streak, labels = true }: { streak: Streak; labels?: boolean }) {
  const posted = streak.weeks.filter((w) => w.posted).length
  return (
    <div>
      <ol aria-label={`Last 12 weeks: ${posted} with a post`} className="grid grid-cols-12 gap-1">
        {streak.weeks.map((week, i) => {
          const name = i === streak.weeks.length - 1 ? 'This week' : weekOf(week.starts_on)
          return (
            <li key={week.starts_on} title={`${name}: ${week.posted ? 'posted' : 'no post'}`}
              className={cn('h-[18px] rounded-[3px] border', week.posted ? 'border-fill-brand bg-fill-brand' : 'border-border-default bg-surface-muted')}>
              <span className="sr-only">{name}: {week.posted ? 'posted' : 'no post'}</span>
            </li>
          )
        })}
      </ol>
      {labels && streak.weeks[0] && (
        <div aria-hidden className="mt-1.5 flex justify-between text-xs text-text-secondary">
          <span>{weekOf(streak.weeks[0].starts_on)}</span>
          <span>This week</span>
        </div>
      )}
    </div>
  )
}

/** Counts the click, then follows the action's link (spec 12.5). */
function track(action: NextAction, position: number, surface: 'goals' | 'dashboard') {
  // rank is spec 17's name; position stays for insights already built on it.
  trackEvent('next_action_clicked', { action_id: action.id, rank: position, position, surface, target_page: action.target.page })
}

/** One action in "Next for you": title, reason, one button and any points. */
export function NextActionRow({ action, position, primary, surface }: { action: NextAction; position: number; primary: boolean; surface: 'goals' | 'dashboard' }) {
  return (
    <li className="flex flex-wrap items-center justify-between gap-x-6 gap-y-2 py-4">
      <div className="min-w-0 flex-1 basis-64">
        <p className="font-semibold text-text-primary">{action.title}</p>
        <p className="text-sm text-text-secondary">{action.reason}</p>
      </div>
      <div className="flex flex-col items-start gap-1 sm:items-end">
        <Button asChild size="sm" variant={primary ? 'default' : 'outline'}>
          <Link to={actionHref(action.target)} onClick={() => track(action, position, surface)}>{action.cta_label}</Link>
        </Button>
        {action.points_hint && <span className="text-sm text-text-secondary">{action.points_hint}</span>}
      </div>
    </li>
  )
}

/** The first action, on the Dashboard: the page's only filled button (spec 10.1). */
export function FirstAction({ action }: { action: NextAction }) {
  return (
    <div className="space-y-1">
      <p className="text-sm text-text-secondary">Next for you</p>
      <p className="font-semibold text-text-primary">{action.title}</p>
      <p className="text-sm text-text-secondary">{action.reason}</p>
      <div className="flex flex-wrap items-center gap-3 pt-2">
        <Button asChild size="sm">
          <Link to={actionHref(action.target)} onClick={() => track(action, 1, 'dashboard')}>{action.cta_label}</Link>
        </Button>
        {action.points_hint && <span className="text-sm text-text-secondary">{action.points_hint}</span>}
      </div>
    </div>
  )
}
