import type { PostingSlot, PostingWindow } from '@/api/postingWindows'
import type { CalendarEvent } from '@/types'
import { cn } from '@/lib/utils'
import { AccountBadge } from '@/components/social/NetworkLogo'
import { networkName } from '@/lib/social'
import { clock, insideAny, wallClock } from '@/utils/postingWindows'

interface Props {
  /** The day shown, "2026-12-21". */
  day: string
  timeZone: string
  windows: PostingWindow[]
  /** Posts already limited to this day. */
  events: CalendarEvent[]
  slots: PostingSlot[]
  onOpenEvent: (event: CalendarEvent) => void
  onOpenSlot: (slot: PostingSlot) => void
}

type Row =
  | { kind: 'post'; minute: number; event: CalendarEvent }
  | { kind: 'slot'; minute: number; slot: PostingSlot }

/**
 * The Calendar's Day view: one row per post in time order. The week grid
 * stacks posts that share a time on top of each other; here each gets its own
 * row, so none can hide another.
 */
export function DayView({ day, timeZone, windows, events, slots, onOpenEvent, onOpenSlot }: Props) {
  const rows: Row[] = [
    ...events.map((event) => ({ kind: 'post' as const, event, minute: wallClock(new Date(event.scheduled_for), timeZone).minute })),
    ...slots
      .map((slot) => ({ slot, at: wallClock(new Date(slot.at), timeZone) }))
      .filter((s) => s.at.ymd === day)
      .map((s) => ({ kind: 'slot' as const, slot: s.slot, minute: s.at.minute })),
  ].sort((a, b) => a.minute - b.minute || (a.kind === b.kind ? 0 : a.kind === 'post' ? -1 : 1))

  return (
    <div>
      {events.length === 0 && (
        <p className="mb-3 rounded-md border border-dashed border-border-subtle px-4 py-6 text-center text-sm text-text-secondary">
          Nothing is scheduled for this day.
        </p>
      )}
      <ul className="divide-y divide-border-subtle rounded-md border border-border-subtle" aria-label="Posts and open slots for this day">
        {rows.map((row) => (
          <li key={row.kind === 'post' ? row.event.id : `slot-${row.slot.at}`} className="flex items-stretch">
            <span className="w-20 shrink-0 px-3 py-3 text-sm font-semibold text-text-secondary">{clock(row.minute, true)}</span>
            {row.kind === 'post'
              ? <PostRow event={row.event} outside={windows.length > 0 && !insideAny(windows, new Date(row.event.scheduled_for), timeZone)} onOpen={onOpenEvent} />
              : (
                <button
                  type="button"
                  onClick={() => onOpenSlot(row.slot)}
                  className="m-1.5 flex-1 rounded border border-dashed border-fill-brand px-3 py-1.5 text-left text-sm text-text-link hover:bg-fill-brand-subtle focus-visible:outline focus-visible:outline-2 focus-visible:outline-ring"
                  aria-label={`Open slot ${clock(row.minute, true)}, ${row.slot.window_name}. Write a post for this time.`}
                >
                  Open slot · {row.slot.window_name}
                </button>
              )}
          </li>
        ))}
      </ul>
    </div>
  )
}

function PostRow({ event, outside, onOpen }: { event: CalendarEvent; outside: boolean; onOpen: (event: CalendarEvent) => void }) {
  const scheduled = event.status === 'scheduled' || event.status === 'publishing' || event.status === 'processing'
  const state = event.status === 'failed' ? 'Failed' : scheduled ? 'Scheduled' : 'Published'
  const where = event.social_account
    ? `${event.social_account.name} on ${networkName(event.social_account.platform)}`
    : event.platform ? networkName(event.platform) : 'Planning entry'
  return (
    <button
      type="button"
      onClick={() => onOpen(event)}
      aria-label={`${where}: ${event.title}. ${outside ? `${state}, outside a window` : state}`}
      className={cn(
        'm-1.5 flex flex-1 items-start gap-3 rounded-md bg-surface-raised p-2.5 text-left text-sm shadow-sm',
        scheduled ? 'border-2 border-fill-brand' : 'border border-border-default',
      )}
    >
      <AccountBadge
        platform={event.social_account?.platform ?? event.platform}
        name={event.social_account?.name ?? event.creator?.display_name}
        avatarUrl={event.social_account?.avatar_url ?? (event.social_account ? null : event.creator?.photo_url)}
        size="xs"
      />
      <span className="min-w-0 flex-1">
        <span className="block text-xs text-text-secondary">{where}</span>
        <span className="line-clamp-2">{event.title}</span>
      </span>
      <span className={cn('shrink-0 text-xs', outside ? 'text-status-warning-text' : 'text-text-secondary')}>
        {outside ? `${state}, outside a window` : state}
      </span>
    </button>
  )
}
