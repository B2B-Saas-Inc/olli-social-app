import { apiClient } from './client'
import {
  parsePreferencesResponse,
  type NotificationPreferences,
  type NotificationPreferencesState,
} from '@/lib/notificationPreferences'

export type {
  NotificationChannelPrefs,
  NotificationPreferences,
  NotificationPreferencesState,
} from '@/lib/notificationPreferences'

export const notificationPreferencesApi = {
  async get(workspaceId: string): Promise<NotificationPreferencesState> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/notification_preferences`)
    return parsePreferencesResponse(response.data)
  },

  async update(
    workspaceId: string,
    preferences: NotificationPreferences
  ): Promise<NotificationPreferences> {
    const response = await apiClient.patch(
      `/workspaces/${workspaceId}/notification_preferences`,
      { preferences }
    )
    return parsePreferencesResponse(response.data).preferences
  },
}
