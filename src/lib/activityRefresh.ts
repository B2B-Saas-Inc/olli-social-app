import type { QueryClient } from '@tanstack/react-query'

const CAMPAIGNS = ['campaigns', 'campaign', 'my-campaigns']

// The lists each event changes, named by the first part of their query keys.
// The workspace id is always the second.
const EVENT_QUERIES = new Map(Object.entries({
  draft_updated: ['drafts'],
  draft_deleted: ['drafts'],
  campaign_updated: CAMPAIGNS,
  // Its drafts and calendar events stay, no longer part of any campaign
  campaign_deleted: [...CAMPAIGNS, 'drafts', 'calendar_events'],
  calendar_event_updated: ['calendar_events'],
  calendar_event_deleted: ['calendar_events'],
  // An accepted invitation is no longer pending
  member_joined: ['memberships', 'invitations'],
  member_updated: ['memberships'],
  member_removed: ['memberships'],
  // A one-click action was confirmed or refused; points may have changed
  amplification_updated: ['amplification_posts', 'point-balance', 'leaderboard', 'leaderboard-enhanced'],
}))

const ALL_QUERIES = [...new Set([...EVENT_QUERIES.values()].flat())]

// Events arriving together cause one refetch of each list, not one each
export const REFRESH_DELAY_MS = 500

export function createActivityRefresher(queryClient: QueryClient, workspaceId: string) {
  const pending = new Set<string>()
  let timer: ReturnType<typeof setTimeout> | undefined

  function flush() {
    timer = undefined
    pending.forEach((name) => {
      queryClient.invalidateQueries({
        queryKey: [name, workspaceId],
        // The calendar's lookup of a linked event runs once, to open it. Running it
        // again would send the reader away if that refetch failed.
        predicate: (query) => query.queryKey[2] !== 'linked',
      })
    })
    pending.clear()
  }

  function add(names: string[]) {
    names.forEach((name) => pending.add(name))
    // Not restarted by later events, so a steady stream cannot postpone it
    if (pending.size > 0) timer ??= setTimeout(flush, REFRESH_DELAY_MS)
  }

  return {
    received(data: unknown) {
      const type = (data as { type?: string } | null)?.type
      add(EVENT_QUERIES.get(type ?? '') ?? [])
    },
    refreshAll() {
      add(ALL_QUERIES)
    },
    cancel() {
      clearTimeout(timer)
      timer = undefined
      pending.clear()
    },
  }
}
