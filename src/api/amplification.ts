import { apiClient, unwrapResource, unwrapResources } from './client'

export interface AmplificationPost {
  id: string
  original_post_id: string
  platform: string
  content_preview: string | null
  target_audience: string | null
  live_links?: { platform: string; name: string | null; url: string }[]
  post_url: string | null
  metrics: Record<string, number>
  participant_count: number
  current_user_participated: boolean
  submitted_by: { id: string; display_name: string | null; photo_url: string | null } | null
  participants: Array<{ id: string; display_name: string | null; photo_url: string | null; participated_at: string }>
  created_at: string
}

export interface CreateAmplificationPostInput {
  original_post_id: string
  platform: string
  content_preview?: string
  target_audience?: string
  post_url?: string
}

export interface OgPreview {
  title: string | null
  description: string | null
  image_url: string | null
  url: string | null
}

export const amplificationApi = {
  async list(workspaceId: string, filter?: 'all' | 'mine' | 'joined'): Promise<AmplificationPost[]> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/amplification_posts`, {
      params: filter && filter !== 'all' ? { filter } : undefined,
    })
    return unwrapResources<Omit<AmplificationPost, 'id'>>(response.data.data || [])
  },

  async get(workspaceId: string, postId: string): Promise<AmplificationPost> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/amplification_posts/${postId}`)
    return unwrapResource<Omit<AmplificationPost, 'id'>>(response.data.data)
  },

  async create(workspaceId: string, data: CreateAmplificationPostInput): Promise<AmplificationPost> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/amplification_posts`, {
      amplification_post: data,
    })
    return unwrapResource<Omit<AmplificationPost, 'id'>>(response.data.data)
  },

  async fetchPreview(workspaceId: string, url: string): Promise<OgPreview> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/amplification_posts/preview`, {
      params: { url },
    })
    return response.data as OgPreview
  },

  async destroy(workspaceId: string, postId: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/amplification_posts/${postId}`)
  },

  async join(workspaceId: string, postId: string): Promise<void> {
    await apiClient.post(`/workspaces/${workspaceId}/amplification_posts/${postId}/participants`)
  },

  async leave(workspaceId: string, postId: string, participantId: string): Promise<void> {
    await apiClient.delete(
      `/workspaces/${workspaceId}/amplification_posts/${postId}/participants/${participantId}`
    )
  },
}
