import type { AutomationPost } from '@/utils/feedMarks'
import type { PostedBy, PostThumbnail } from '@/types'
import { apiClient, unwrapResources } from './client'

export type FeedSourceType = 'company_post' | 'member_post' | 'rss_item' | 'clip'
export type FeedStatus = 'pending' | 'approved' | 'dismissed'
export type FeedSourceFilter = 'team' | 'rss' | 'clip'

export interface FeedPerson {
  id: string
  display_name: string
  photo_url?: string | null
}

export interface FeedItem {
  id: string
  source_type: FeedSourceType
  status: FeedStatus
  url: string
  canonical_url: string
  title?: string | null
  body_text?: string | null
  site_name?: string | null
  description?: string | null
  quote?: string | null
  note?: string | null
  clip_origin?: 'app' | 'extension' | null
  image_path?: string | null
  image_pending: boolean
  image_width?: number | null
  image_height?: number | null
  pinned: boolean
  pinned_at?: string | null
  approved_at?: string | null
  submitted_by?: FeedPerson | null
  approved_by?: FeedPerson | null
  additional_clips: { quote?: string | null; note?: string | null; at: string; submitted_by?: FeedPerson | null }[]
  calendar_event_id?: string | null
  impressions?: number | null
  /** The network a post went out on. */
  platform?: string | null
  published_at?: string | null
  posted_by?: PostedBy | null
  media?: PostThumbnail | null
  amplify_requested_by?: FeedPerson | null
  /** An automation has already scheduled a post from this item (spec 7.2). */
  automation_scheduled?: boolean
  /** What an automation did with it, and when (spec 6.3). */
  automation_post?: AutomationPost | null
  /** The page's own description of its picture (og:image:alt). */
  image_alt?: string | null
  created_at: string
}

export interface FeedCounts {
  approved: number
  pending: number
  by_source: Record<FeedSourceFilter, number>
  by_source_type: Record<FeedSourceType, { approved: number; pending: number }>
  clipped_this_week: number
}

export interface FeedPage {
  items: FeedItem[]
  counts: FeedCounts
  totalPages: number
}

export interface LinkPreview {
  url: string
  canonical_url?: string | null
  title?: string | null
  site_name?: string | null
  description?: string | null
  image_url?: string | null
  existing_item_id?: string | null
  existing_status?: 'pending' | 'approved' | null
}

export interface FeedSettings {
  approve_company_posts: boolean
  hold_member_posts: boolean
  hold_rss_items: boolean
}

export interface ClipInput {
  url: string
  quote?: string
  note?: string
}

const base = (workspaceId: string) => `/workspaces/${workspaceId}/feed_items`

// The Feed (spec 6, 12.1).
export const feedApi = {
  async list(
    workspaceId: string,
    params: { status: 'approved' | 'pending'; source?: FeedSourceFilter; page?: number; per_page?: number },
  ): Promise<FeedPage> {
    const response = await apiClient.get(base(workspaceId), { params: { per_page: 60, ...params } })
    return {
      items: unwrapResources<FeedItem>(response.data.data),
      counts: response.data.meta.counts,
      totalPages: response.data.meta.total_pages ?? 1,
    }
  },

  async preview(workspaceId: string, url: string): Promise<LinkPreview> {
    const response = await apiClient.post(`${base(workspaceId)}/preview`, { url })
    return response.data.data.attributes
  },

  async clip(workspaceId: string, input: ClipInput): Promise<FeedItem> {
    const response = await apiClient.post(base(workspaceId), { feed_item: input })
    return { ...response.data.data.attributes, id: response.data.data.id }
  },

  async act(workspaceId: string, id: string, action: 'approve' | 'dismiss' | 'pin' | 'unpin'): Promise<FeedItem> {
    const response =
      action === 'unpin'
        ? await apiClient.delete(`${base(workspaceId)}/${id}/pin`)
        : await apiClient.post(`${base(workspaceId)}/${id}/${action}`)
    return { ...response.data.data.attributes, id: response.data.data.id }
  },

  /** The stored picture; the card copy is 640 pixels wide. */
  async image(workspaceId: string, id: string, size: 'card' | 'original' = 'card'): Promise<Blob> {
    const response = await apiClient.get(`${base(workspaceId)}/${id}/image`, {
      params: size === 'card' ? { size: 'card' } : undefined,
      responseType: 'blob',
    })
    return response.data
  },

  async settings(workspaceId: string): Promise<FeedSettings> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/feed_settings`)
    return response.data.data.attributes
  },

  async updateSettings(workspaceId: string, change: Partial<FeedSettings>): Promise<FeedSettings> {
    const response = await apiClient.patch(`/workspaces/${workspaceId}/feed_settings`, { feed_settings: change })
    return response.data.data.attributes
  },
}
