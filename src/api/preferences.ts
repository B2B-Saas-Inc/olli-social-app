import { apiClient } from './client'

export type SideColumnPage = 'dashboard' | 'compose' | 'analytics' | 'feed' | 'automations' | 'goals' | 'calendar'

/** The Calendar's week view: weekdays only, and an hour range (both null: fit the posts and windows). */
export interface CalendarWeekPreferences {
  weekdays_only: boolean
  start_hour: number | null
  end_hour: number | null
}

export const DEFAULT_CALENDAR_WEEK: CalendarWeekPreferences = { weekdays_only: false, start_hour: null, end_hour: null }

export interface UiPreferences {
  sidebar_collapsed: boolean
  side_column_hidden: Partial<Record<SideColumnPage, boolean>>
  calendar_week?: CalendarWeekPreferences
  /** Underline clichés in the post editor. On until the person turns it off. */
  underline_cliches?: boolean
}

export interface UiPreferencesChange {
  sidebar_collapsed?: boolean
  side_column_hidden?: Partial<Record<SideColumnPage, boolean>>
  calendar_week?: Partial<CalendarWeekPreferences>
  underline_cliches?: boolean
}

// The caller's interface preferences in one workspace (spec 4.2, 4.3).
export const preferencesApi = {
  async get(workspaceId: string): Promise<UiPreferences> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/me/preferences`)
    return response.data.data.attributes
  },

  async update(workspaceId: string, change: UiPreferencesChange): Promise<UiPreferences> {
    const response = await apiClient.patch(`/workspaces/${workspaceId}/me/preferences`, { preferences: change })
    return response.data.data.attributes
  },
}
