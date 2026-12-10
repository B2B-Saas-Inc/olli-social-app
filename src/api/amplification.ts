import { apiClient, unwrapResource, unwrapResources } from './client'
import type {
  AmplificationActionRecord,
  AmplificationKind,
  AmplificationMetrics,
  AmplificationOption,
  Verification,
} from '@/lib/amplification'

export type { AmplificationActionRecord, AmplificationKind, AmplificationOption }

export interface AmplificationPost {
  id: string
  original_post_id: string
  platform: string
  content_preview: string | null
  target_audience: string | null
  live_links?: { platform: string; name: string | null; url: string }[]
  post_url: string | null
  metrics: AmplificationMetrics
  participant_count: number
  current_user_participated: boolean
  submitted_by: { id: string; display_name: string | null; photo_url: string | null } | null
  participants: Array<{
    id: string
    display_name: string | null
    photo_url: string | null
    participated_at: string
    verification?: Verification
  }>
  verified_action_count?: number
  // What the signed-in member can do on each network, through their own accounts
  my_options?: AmplificationOption[]
  my_actions?: AmplificationActionRecord[]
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

  // Asks Olli to like, comment on or repost through the member's own account.
  // The answer is 202: the network's confirmation arrives on a later fetch.
  async act(
    workspaceId: string,
    postId: string,
    input: { platform: string; kind: AmplificationKind; body?: string },
  ): Promise<AmplificationActionRecord> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/amplification_posts/${postId}/actions`, input)
    return response.data.data as AmplificationActionRecord
  },

  // Records a share the member made by hand. Olli cannot check it.
  async selfReport(workspaceId: string, postId: string, platform: string): Promise<AmplificationActionRecord> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/amplification_posts/${postId}/actions/self_report`,
      { platform },
    )
    return response.data.data as AmplificationActionRecord
  },

  async suggestComment(workspaceId: string, postId: string, platform: string): Promise<string> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/amplification_posts/${postId}/actions/suggest_comment`,
      { platform },
    )
    return (response.data.data?.content as string) ?? ''
  },

  async leave(workspaceId: string, postId: string, participantId: string): Promise<void> {
    await apiClient.delete(
      `/workspaces/${workspaceId}/amplification_posts/${postId}/participants/${participantId}`
    )
  },
}
