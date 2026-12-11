import { apiClient } from './client'

export type SideColumnPage = 'dashboard' | 'compose' | 'analytics' | 'feed' | 'automations' | 'goals' | 'calendar'

export interface UiPreferences {
  sidebar_collapsed: boolean
  side_column_hidden: Partial<Record<SideColumnPage, boolean>>
}

export interface UiPreferencesChange {
  sidebar_collapsed?: boolean
  side_column_hidden?: Partial<Record<SideColumnPage, boolean>>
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
