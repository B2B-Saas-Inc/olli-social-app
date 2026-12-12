import type { PostingSlot, PostingWindow } from '@/api/postingWindows'
import type { CalendarEvent } from '@/types'
import { cn } from '@/lib/utils'
import { AccountBadge } from '@/components/social/NetworkLogo'
import { networkName } from '@/lib/social'
import { DAY_SHORT, addDays, clock, gridHours, insideAny, wallClock } from '@/utils/postingWindows'

/** Height of one hour in the grid. */
const HOUR_PX = 48

interface Props {
  monday: string
  timeZone: string
  now: Date
  windows: PostingWindow[]
  events: CalendarEvent[]
  slots: PostingSlot[]
  selectedWindowId: string | null
  onSelectWindow: (id: string) => void
  onOpenEvent: (event: CalendarEvent) => void
  onOpenSlot: (slot: PostingSlot) => void
  /** Show Monday to Friday only. */
  weekdaysOnly?: boolean
  /** Show only these hours; null fits the grid to the windows and posts. */
  hourRange?: { from: number; to: number } | null
  /** Clears the day and hour limits, offered when they hide some of this week's posts. */
  onShowAll?: () => void
}

const top = (minute: number, from: number) => ((minute - from * 60) / 60) * HOUR_PX
const dayNumber = (ymd: string) => Number(ymd.slice(8))

/**
 * The Calendar's Week view (spec 8.2): a window-name column, an hours column,
 * then Monday to Sunday in the workspace's time zone, with windows as shaded
 * bands, posts as cards and open slots as dashed pills.
 */
export function WeekView({
  monday, timeZone, now, windows, events, slots, selectedWindowId, onSelectWindow, onOpenEvent, onOpenSlot,
  weekdaysOnly = false, hourRange = null, onShowAll,
}: Props) {
  const days = Array.from({ length: weekdaysOnly ? 5 : 7 }, (_, i) => addDays(monday, i))
  const today = wallClock(now, timeZone)
  const placed = events.map((event) => ({ event, at: wallClock(new Date(event.scheduled_for), timeZone) }))
  const placedSlots = slots.map((slot) => ({ slot, at: wallClock(new Date(slot.at), timeZone) }))
  const fitted = gridHours(windows, placed.filter((p) => days.includes(p.at.ymd)).map((p) => p.at.minute))
  const { from, to } = hourRange ?? fitted
  const shown = (minute: number) => minute >= from * 60 && minute < to * 60
  // Posts the chosen days or hours leave out, so they are never silently missing.
  const weekDays = Array.from({ length: 7 }, (_, i) => addDays(monday, i))
  const hidden = placed.filter((p) => weekDays.includes(p.at.ymd) && (!days.includes(p.at.ymd) || !shown(p.at.minute))).length
  // A window band cut to the hours shown; null when it falls outside them.
  const band = (w: PostingWindow) => {
    const start = Math.max(w.start_minute, from * 60)
    const end = Math.min(w.end_minute, to * 60)
    return end > start ? { top: top(start, from), height: ((end - start) / 60) * HOUR_PX } : null
  }
  const height = (to - from) * HOUR_PX
  const hours = Array.from({ length: to - from + 1 }, (_, i) => from + i)
  const columns = weekdaysOnly ? 'grid grid-cols-[5.5rem_3.5rem_repeat(5,minmax(5.5rem,1fr))]' : 'grid grid-cols-[5.5rem_3.5rem_repeat(7,minmax(5.5rem,1fr))]'

  return (
    <div className="overflow-x-auto">
      {hidden > 0 && (
        <p className="mb-2 flex flex-wrap items-center gap-2 text-sm text-text-secondary" role="status">
          {hidden === 1 ? 'One post this week is' : `${hidden} posts this week are`} outside the days and hours shown.
          {onShowAll && (
            <button type="button" onClick={onShowAll} className="text-text-link underline-offset-2 hover:underline">Show the whole week</button>
          )}
        </p>
      )}
      <div className={weekdaysOnly ? 'min-w-[38rem]' : 'min-w-[46rem]'}>
        <div className={cn(columns, 'border-b border-border-subtle pb-2 text-sm')}>
          <div className="px-2 text-text-secondary">Windows</div>
          <div />
          {days.map((ymd, i) => (
            <div key={ymd} className={cn('px-2', ymd === today.ymd ? 'font-semibold text-text-link' : 'text-text-secondary')}>
              {DAY_SHORT[i]} <span className="font-semibold">{dayNumber(ymd)}</span>
              {ymd === today.ymd && <span className="sr-only"> (today)</span>}
            </div>
          ))}
        </div>

        <div className={cn(columns, 'pt-2')} style={{ height: height + 16 }}>
          <div className="relative" aria-label="Posting windows" role="list">
            {windows.filter((w) => band(w)).map((w) => (
              <button
                key={w.id}
                type="button"
                role="listitem"
                onClick={() => onSelectWindow(w.id)}
                aria-pressed={w.id === selectedWindowId}
                className={cn(
                  'absolute inset-x-0 flex flex-col justify-center rounded-l-md px-2 text-left text-xs',
                  w.id === selectedWindowId ? 'border-l-2 border-fill-brand bg-fill-selected font-semibold' : 'bg-fill-brand-subtle',
                )}
                style={band(w) ?? undefined}
              >
                <span className="text-sm text-text-primary">{w.name}</span>
                <span className="font-normal text-text-secondary">{clock(w.start_minute)}–{clock(w.end_minute)}</span>
              </button>
            ))}
          </div>

          <div className="relative" aria-hidden>
            {hours.map((h) => (
              <span key={h} className="absolute right-2 -translate-y-1/2 text-xs text-text-secondary" style={{ top: (h - from) * HOUR_PX }}>
                {clock((h % 24) * 60).replace(':00', '')}
              </span>
            ))}
          </div>

          {days.map((ymd, weekday) => (
            <div key={ymd} className="relative border-l border-border-subtle" aria-label={`${DAY_SHORT[weekday]} ${dayNumber(ymd)}`} role="group">
              {hours.map((h) => (
                <div key={h} className="absolute inset-x-0 border-t border-border-subtle" style={{ top: (h - from) * HOUR_PX }} aria-hidden />
              ))}
              {windows.filter((w) => w.days.includes(weekday) && band(w)).map((w) => (
                <div
                  key={w.id}
                  aria-hidden
                  className={cn('absolute inset-x-0', w.id === selectedWindowId ? 'bg-fill-selected' : 'bg-fill-brand-subtle')}
                  style={band(w) ?? undefined}
                />
              ))}
              {ymd === today.ymd && today.minute >= from * 60 && today.minute <= to * 60 && (
                <div className="absolute inset-x-0 z-20 border-t-2 border-text-primary" style={{ top: top(today.minute, from) }}>
                  <span className="absolute -left-1 -top-[5px] h-2 w-2 rounded-full bg-text-primary" />
                  <span className="sr-only">Now</span>
                </div>
              )}
              {placed.filter((p) => p.at.ymd === ymd && shown(p.at.minute)).map(({ event, at }) => (
                <PostCard key={event.id} event={event} minute={at.minute} from={from} outside={windows.length > 0 && !insideAny(windows, new Date(event.scheduled_for), timeZone)} onOpen={onOpenEvent} />
              ))}
              {placedSlots.filter((p) => p.at.ymd === ymd && shown(p.at.minute)).map(({ slot, at }) => (
                <button
                  key={slot.at}
                  type="button"
                  onClick={() => onOpenSlot(slot)}
                  className="absolute inset-x-1 z-10 rounded border border-dashed border-fill-brand bg-surface-raised px-1.5 text-left text-xs text-text-link hover:bg-fill-brand-subtle focus-visible:outline focus-visible:outline-2 focus-visible:outline-ring"
                  style={{ top: top(at.minute, from) + 2, height: 20 }}
                  aria-label={`Open slot ${clock(at.minute, true)}, ${slot.window_name}. Write a post for this time.`}
                >
                  {clock(at.minute, true)}
                </button>
              ))}
            </div>
          ))}
        </div>

        <ul className="mt-3 flex flex-wrap gap-x-6 gap-y-2 text-xs text-text-secondary" aria-label="Key">
          <li className="flex items-center gap-2"><span className="h-3 w-5 rounded-sm bg-fill-brand-subtle" aria-hidden />Posting window</li>
          <li className="flex items-center gap-2"><span className="h-3 w-5 rounded-sm border border-dashed border-fill-brand" aria-hidden />Open slot</li>
          <li className="flex items-center gap-2"><span className="h-3 w-5 rounded-sm border-2 border-fill-brand" aria-hidden />Scheduled</li>
          <li className="flex items-center gap-2"><span className="h-3 w-5 rounded-sm border border-border-default" aria-hidden />Published</li>
        </ul>
      </div>
    </div>
  )
}

function PostCard({ event, minute, from, outside, onOpen }: { event: CalendarEvent; minute: number; from: number; outside: boolean; onOpen: (event: CalendarEvent) => void }) {
  const scheduled = event.status === 'scheduled' || event.status === 'publishing' || event.status === 'processing'
  const state = event.status === 'failed' ? 'Failed' : scheduled ? 'Scheduled' : 'Published'
  return (
    <button
      type="button"
      onClick={() => onOpen(event)}
      aria-label={`${clock(minute, true)}, ${event.social_account ? `${event.social_account.name} on ${networkName(event.social_account.platform)}` : event.platform ? networkName(event.platform) : 'planning entry'}: ${event.title}. ${outside ? `${state}, outside a window` : state}`}
      className={cn(
        'absolute inset-x-1 z-10 overflow-hidden rounded-md bg-surface-raised p-1.5 text-left text-[11px] leading-tight shadow-sm',
        scheduled ? 'border-2 border-fill-brand' : 'border border-border-default',
      )}
      style={{ top: top(minute, from) + 2, minHeight: 60 }}
    >
      <span className="flex items-center gap-1.5">
        <AccountBadge
          platform={event.social_account?.platform ?? event.platform}
          name={event.social_account?.name ?? event.creator?.display_name}
          avatarUrl={event.social_account?.avatar_url ?? (event.social_account ? null : event.creator?.photo_url)}
          size="xs"
        />
        <span className="font-semibold">{clock(minute, true)}</span>
      </span>
      <span className="mt-0.5 line-clamp-2">{event.title}</span>
      <span className={cn('block', outside ? 'text-status-warning-text' : 'text-text-secondary')}>
        {outside ? `${state}, outside a window` : state}
      </span>
    </button>
  )
}
