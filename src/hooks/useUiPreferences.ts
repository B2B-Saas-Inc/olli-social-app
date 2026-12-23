import { useCallback } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { DEFAULT_CALENDAR_WEEK, preferencesApi, type CalendarWeekPreferences, type SideColumnPage, type UiPreferences, type UiPreferencesChange } from '@/api/preferences'
import { useWorkspace } from './useWorkspace'
import { useTrack } from './useTrack'

const EMPTY: UiPreferences = { sidebar_collapsed: false, side_column_hidden: {} }

// The server copy follows the person across devices. A local copy paints the last
// known state before the request answers, so the sidebar does not jump on load.
const storageKey = (workspaceId: string) => `olli:ui-preferences:${workspaceId}`

function readLocal(workspaceId: string): UiPreferences | undefined {
  try {
    const raw = window.localStorage.getItem(storageKey(workspaceId))
    return raw ? { ...EMPTY, ...JSON.parse(raw) } : undefined
  } catch {
    return undefined
  }
}

function writeLocal(workspaceId: string, prefs: UiPreferences) {
  try {
    window.localStorage.setItem(storageKey(workspaceId), JSON.stringify(prefs))
  } catch {
    // Storage can be full or blocked; the server copy still holds the choice.
  }
}

function merge(prefs: UiPreferences, change: UiPreferencesChange): UiPreferences {
  return {
    sidebar_collapsed: change.sidebar_collapsed ?? prefs.sidebar_collapsed,
    side_column_hidden: { ...prefs.side_column_hidden, ...change.side_column_hidden },
    calendar_week: { ...DEFAULT_CALENDAR_WEEK, ...prefs.calendar_week, ...change.calendar_week },
    underline_cliches: change.underline_cliches ?? prefs.underline_cliches,
  }
}

export function useUiPreferences() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const queryKey = ['ui-preferences', workspaceId]
  const track = useTrack()

  const query = useQuery({
    queryKey,
    queryFn: async () => {
      const prefs = await preferencesApi.get(workspaceId)
      writeLocal(workspaceId, prefs)
      return prefs
    },
    enabled: !!workspaceId,
    placeholderData: () => (workspaceId ? readLocal(workspaceId) : undefined),
    staleTime: 1000 * 60 * 10,
  })

  const mutation = useMutation({
    mutationFn: (change: UiPreferencesChange) => preferencesApi.update(workspaceId, change),
    onMutate: async (change) => {
      await queryClient.cancelQueries({ queryKey })
      const previous = queryClient.getQueryData<UiPreferences>(queryKey) ?? readLocal(workspaceId) ?? EMPTY
      const next = merge(previous, change)
      queryClient.setQueryData(queryKey, next)
      writeLocal(workspaceId, next)
      return { previous }
    },
    onError: (_error, _change, context) => {
      // The server refused the change: show the saved state again, here and in the local copy.
      if (context?.previous) {
        queryClient.setQueryData(queryKey, context.previous)
        writeLocal(workspaceId, context.previous)
      }
    },
    onSuccess: (prefs) => {
      queryClient.setQueryData(queryKey, prefs)
      writeLocal(workspaceId, prefs)
    },
  })

  const prefs = query.data ?? EMPTY

  const setSidebarCollapsed = useCallback(
    (collapsed: boolean) => {
      track('sidebar_collapsed', { page: 'shell', collapsed })
      mutation.mutate({ sidebar_collapsed: collapsed })
    },
    [mutation, track],
  )

  const setSideColumnHidden = useCallback(
    (page: SideColumnPage, hidden: boolean) => {
      track('side_column_hidden', { page, collapsed: hidden })
      mutation.mutate({ side_column_hidden: { [page]: hidden } })
    },
    [mutation, track],
  )

  const setCalendarWeek = useCallback(
    (change: Partial<CalendarWeekPreferences>) => {
      track('calendar_week_view_changed', change)
      mutation.mutate({ calendar_week: change })
    },
    [mutation, track],
  )

  const setUnderlineCliches = useCallback(
    (on: boolean) => {
      track('cliche_underlines_changed', { on })
      mutation.mutate({ underline_cliches: on })
    },
    [mutation, track],
  )

  return {
    sidebarCollapsed: prefs.sidebar_collapsed,
    calendarWeek: { ...DEFAULT_CALENDAR_WEEK, ...prefs.calendar_week },
    setCalendarWeek,
    // Off until the choice is known, so nobody who turned it off downloads the font.
    underlineCliches: !!query.data && query.data.underline_cliches !== false,
    setUnderlineCliches,
    isSideColumnHidden: (page: SideColumnPage) => prefs.side_column_hidden[page] === true,
    setSidebarCollapsed,
    setSideColumnHidden,
  }
}
