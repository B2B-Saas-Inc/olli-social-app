import { apiClient } from './client'
import type { MentionProfile, MentionSuggestion } from '@/lib/mentions'

export type MentionPick = { key: string } | { key: 'linkedin'; profile: string; name: string }

// The workspace's mention directory: who can be tagged, and who a post tags.
export const mentionsApi = {
  async lookup(workspaceId: string, ids: string[]): Promise<MentionProfile[]> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/mentions`, { params: { ids: ids.join(',') } })
    return data.data
  },

  async suggestions(workspaceId: string, q: string): Promise<MentionSuggestion[]> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/mentions/suggestions`, { params: { q } })
    return data.data
  },

  /** Bluesky's public directory. X is never searched: every X API call is billed. */
  async bluesky(workspaceId: string, q: string): Promise<MentionSuggestion[]> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/mentions/bluesky`, { params: { q } })
    return data.data
  },

  async pick(workspaceId: string, pick: MentionPick): Promise<MentionProfile> {
    const { data } = await apiClient.post(`/workspaces/${workspaceId}/mentions`, pick)
    return data.data
  },
}
