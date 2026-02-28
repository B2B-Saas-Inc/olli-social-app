import { apiClient } from './client'

export interface NotificationChannelPrefs {
  in_app: boolean
  slack: boolean
  email: boolean
}

export interface NotificationPreferences {
  amplification: NotificationChannelPrefs
  campaign: NotificationChannelPrefs
  support: NotificationChannelPrefs
  calendar: NotificationChannelPrefs
  system: NotificationChannelPrefs
}

export const notificationPreferencesApi = {
  async get(workspaceId: string): Promise<NotificationPreferences> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/notification_preferences`
    )
    return response.data.data || response.data
  },

  async update(
    workspaceId: string,
    preferences: NotificationPreferences
  ): Promise<NotificationPreferences> {
    const response = await apiClient.put(
      `/workspaces/${workspaceId}/notification_preferences`,
      { notification_preferences: preferences }
    )
    return response.data.data || response.data
  },
}
