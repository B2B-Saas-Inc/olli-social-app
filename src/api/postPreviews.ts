import { apiClient } from './client'
import type { PostPreviewData } from '@/components/social/PostPreview'

export interface PreviewLink {
  token: string
  url: string
  created_at: string
}

// A post as it will look in its network's feed, and the share links that show it without a login.
export const postPreviewsApi = {
  async get(workspaceId: string, eventId: string): Promise<PostPreviewData> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/calendar_events/${eventId}/preview`)
    return response.data.data
  },

  /** The active share link, or null when there is none. */
  async link(workspaceId: string, eventId: string): Promise<PreviewLink | null> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/calendar_events/${eventId}/preview_link`)
    return response.data.data ?? null
  },

  /** Returns the active share link, making one if there is none. */
  async createLink(workspaceId: string, eventId: string): Promise<PreviewLink> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/calendar_events/${eventId}/preview_link`)
    return response.data.data
  },

  async revokeLink(workspaceId: string, eventId: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/calendar_events/${eventId}/preview_link`)
  },

  /** The shared preview, for anyone with the link. */
  async shared(token: string): Promise<PostPreviewData> {
    const response = await apiClient.get(`/public/post_previews/${encodeURIComponent(token)}`)
    return response.data.data
  },

  /** For a signed-in member: where the shared post lives in the app. */
  async resolve(token: string): Promise<{ workspace_id: string; calendar_event_id: string }> {
    const response = await apiClient.get(`/post_previews/${encodeURIComponent(token)}/resolve`)
    return response.data.data
  },
}
