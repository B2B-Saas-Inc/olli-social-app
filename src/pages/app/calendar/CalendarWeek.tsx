import { useEffect, useMemo, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { ChevronLeft, ChevronRight, SlidersHorizontal } from 'lucide-react'
import toast from 'react-hot-toast'
import { calendarApi } from '@/api/calendar'
import { postingWindowsApi, type PostingSlot } from '@/api/postingWindows'
import { workspacesApi } from '@/api/workspaces'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { DayView } from '@/components/posting/DayView'
import { WeekView } from '@/components/posting/WeekView'
import { WindowSettings } from '@/components/posting/WindowSettings'
import { WeekViewOptions } from '@/components/posting/WeekViewOptions'
import { Button } from '@/components/ui/button'
import { usePostingWindows } from '@/hooks/usePostingWindows'
import { useRole } from '@/hooks/useRole'
import { useUiPreferences } from '@/hooks/useUiPreferences'
import { useWorkspace } from '@/hooks/useWorkspace'
import type { CalendarEvent } from '@/types'
import { apiErrorMessage } from '@/utils/apiError'
import { trackEvent } from '@/lib/posthog'
import { addDays, dayLabel, mondayOf, stateSentence, wallClock, weekLabel } from '@/utils/postingWindows'

/** Remembers that an admin kept the workspace's time zone, so the question is asked once. */
const TZ_KEPT = 'olli.posting.timeZoneKept'

interface Props {
  /** The page header, given the state sentence as its description (spec 8.2). */
  header: (description: string) => React.ReactNode
  /** The Week and Month switch, which the page owns. */
  viewSwitch: React.ReactNode
  onOpenEvent: (event: CalendarEvent) => void
  /** Week shows the grid; day lists every post of one day. */
  mode?: 'week' | 'day'
}

/** The Calendar's Week view with posting windows (spec 8.2, 8.3, 11.8). */
export function CalendarWeek({ header, viewSwitch, onOpenEvent, mode = 'week' }: Props) {
  const { workspace, workspaceId } = useWorkspace()
  const { isAdmin } = useRole()
  const navigate = useNavigate()
  const windowsQuery = usePostingWindows(workspaceId)
  const timeZone = windowsQuery.data?.timeZone ?? 'UTC'
  const [now, setNow] = useState(() => new Date())
  // The date the view is on; null follows today. Week mode uses its Monday.
  const [date, setDate] = useState<string | null>(null)
  const [selectedId, setSelectedId] = useState<string | null>(null)
  const [showSettings, setShowSettings] = useState(true)
  const { calendarWeek, setCalendarWeek } = useUiPreferences()

  useEffect(() => {
    const timer = setInterval(() => setNow(new Date()), 60_000)
    return () => clearInterval(timer)
  }, [])

  const today = wallClock(now, timeZone).ymd
  const thisMonday = mondayOf(today)
  const isDay = mode === 'day'
  const day = date ?? today
  const week = mondayOf(day)
  const step = isDay ? 1 : 7
  const sunday = addDays(week, 6)

  // A day either side, so posts near midnight in the workspace's zone are fetched.
  const eventsQuery = useQuery({
    queryKey: ['calendar_events', workspaceId, 'week', week],
    // Every page: the API caps a page at 100 posts.
    queryFn: () => calendarApi.listAll(workspaceId, {
      start_date: `${addDays(week, -1)}T00:00:00Z`,
      end_date: `${addDays(week, 8)}T00:00:00Z`,
    }),
    enabled: !!workspaceId && !!windowsQuery.data,
  })
  const slotsQuery = useQuery({
    queryKey: ['posting_slots', workspaceId, week],
    queryFn: () => postingWindowsApi.slots(workspaceId, { from: week, to: sunday }),
    enabled: !!workspaceId && (windowsQuery.data?.windows.length ?? 0) > 0,
  })
  const nextQuery = useQuery({
    queryKey: ['posting_slots', workspaceId, 'next'],
    queryFn: () => postingWindowsApi.next(workspaceId, []),
    enabled: !!workspaceId && (windowsQuery.data?.windows.length ?? 0) > 0,
  })

  const events = useMemo(() => {
    const days = new Set(isDay ? [day] : Array.from({ length: 7 }, (_, i) => addDays(week, i)))
    return (eventsQuery.data?.events ?? [])
      .filter((e) => days.has(wallClock(new Date(e.scheduled_for), timeZone).ymd))
      .sort((a, b) => a.scheduled_for.localeCompare(b.scheduled_for))
  }, [eventsQuery.data, week, day, isDay, timeZone])

  if (windowsQuery.isLoading) return <>{header('')}<LoadingSpinner /></>
  if (windowsQuery.isError || !windowsQuery.data) {
    return <>{header('')}<p className="text-sm text-destructive">{apiErrorMessage(windowsQuery.error, 'The posting windows could not be loaded.')}</p></>
  }

  const { windows, settings } = windowsQuery.data
  const scheduled = events.filter((e) => e.status === 'scheduled').length
  const next = nextQuery.data ? new Date(nextQuery.data.at) : null
  const openSlot = (slot: PostingSlot) => {
    const window = windows.find((w) => w.id === slot.window_id)
    const params = new URLSearchParams({ at: slot.at, networks: (window?.platforms ?? []).join(',') })
    trackEvent('next_open_slot_used', { surface: 'calendar' })
    navigate(`/compose?${params}`)
  }

  return (
    <div className="space-y-4">
      {header(windows.length && nextQuery.isLoading ? '' : stateSentence(windows.length, scheduled, next, now, timeZone))}

      {isAdmin && <TimeZoneCheck workspaceId={workspaceId} timeZone={timeZone} />}

      <div className="flex flex-wrap items-center gap-2">
        {viewSwitch}
        <div className="flex items-center">
          <Button variant="ghost" size="icon" aria-label={isDay ? 'Previous day' : 'Previous week'} onClick={() => setDate(addDays(isDay ? day : week, -step))}><ChevronLeft className="h-4 w-4" /></Button>
          <h2 className="min-w-[10rem] text-center font-semibold" aria-live="polite">{isDay ? dayLabel(day) : weekLabel(week)}</h2>
          <Button variant="ghost" size="icon" aria-label={isDay ? 'Next day' : 'Next week'} onClick={() => setDate(addDays(isDay ? day : week, step))}><ChevronRight className="h-4 w-4" /></Button>
        </div>
        <Button variant="outline" size="sm" onClick={() => setDate(null)} disabled={isDay ? day === today : week === thisMonday}>Today</Button>
        <span className="ml-auto text-sm text-text-secondary">Times are in the workspace's time zone, {timeZone}.</span>
        {!isDay && <WeekViewOptions value={calendarWeek} onChange={setCalendarWeek} />}
        <Button variant="outline" size="sm" aria-expanded={showSettings} aria-controls="window-settings" onClick={() => setShowSettings((s) => !s)}>
          <SlidersHorizontal className="mr-2 h-4 w-4" aria-hidden />
          {showSettings ? 'Hide window settings' : 'Show window settings'}
        </Button>
      </div>

      {/* With the settings hidden the week takes the whole width. */}
      <div className={showSettings ? 'grid gap-8 xl:grid-cols-[minmax(0,1fr)_20rem]' : 'grid'}>
        <div>
          {eventsQuery.isLoading ? <LoadingSpinner /> : isDay ? (
            <DayView
              day={day}
              timeZone={timeZone}
              windows={windows}
              events={events}
              slots={slotsQuery.data ?? []}
              onOpenEvent={onOpenEvent}
              onOpenSlot={openSlot}
            />
          ) : (
            <WeekView
              monday={week}
              timeZone={timeZone}
              now={now}
              windows={windows}
              events={events}
              slots={slotsQuery.data ?? []}
              selectedWindowId={selectedId}
              onSelectWindow={(id) => { setSelectedId(id); setShowSettings(true) }}
              onOpenEvent={onOpenEvent}
              onOpenSlot={openSlot}
              weekdaysOnly={calendarWeek.weekdays_only}
              hourRange={calendarWeek.start_hour != null && calendarWeek.end_hour != null ? { from: calendarWeek.start_hour, to: calendarWeek.end_hour } : null}
              onShowAll={() => setCalendarWeek({ weekdays_only: false, start_hour: null, end_hour: null })}
            />
          )}
          {eventsQuery.isError && <p className="mt-2 text-sm text-destructive">{apiErrorMessage(eventsQuery.error, 'This week\'s posts could not be loaded.')}</p>}
        </div>
        {showSettings && (
          <div id="window-settings">
            <WindowSettings
              workspaceId={workspaceId}
              workspaceName={workspace?.name ?? 'this workspace'}
              windows={windows}
              settings={settings}
              isAdmin={isAdmin}
              selectedId={selectedId}
              onSelect={setSelectedId}
            />
          </div>
        )}
      </div>
    </div>
  )
}

/**
 * Spec 11.8: on the first visit to the week view, an admin confirms the
 * workspace's time zone, offered from their browser's.
 */
function TimeZoneCheck({ workspaceId, timeZone }: { workspaceId: string; timeZone: string }) {
  const queryClient = useQueryClient()
  const browser = Intl.DateTimeFormat().resolvedOptions().timeZone
  const [kept, setKept] = useState(() => localStorage.getItem(`${TZ_KEPT}.${workspaceId}`) === timeZone)
  const update = useMutation({
    mutationFn: () => workspacesApi.update(workspaceId, { time_zone: browser }),
    onSuccess: () => {
      toast.success(`The workspace now uses ${browser}.`)
      queryClient.invalidateQueries({ queryKey: ['workspaces'] })
      queryClient.invalidateQueries({ queryKey: ['posting_windows', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['posting_slots', workspaceId] })
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The time zone was not changed.')),
  })
  if (kept || !browser || browser === timeZone) return null

  const keep = () => { localStorage.setItem(`${TZ_KEPT}.${workspaceId}`, timeZone); setKept(true) }
  return (
    <div role="region" aria-label="Workspace time zone" className="flex flex-wrap items-center gap-3 rounded-md border border-border-brand-subtle bg-fill-brand-subtle px-4 py-3 text-sm">
      <p className="flex-1">
        Posting windows use the workspace's time zone, now <strong>{timeZone}</strong>. Your browser is in <strong>{browser}</strong>.
      </p>
      <Button size="sm" onClick={() => update.mutate()} disabled={update.isPending}>Use {browser}</Button>
      <Button size="sm" variant="ghost" onClick={keep}>Keep {timeZone}</Button>
    </div>
  )
}
