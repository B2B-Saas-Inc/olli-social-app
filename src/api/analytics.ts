import { apiClient } from './client'
import type { NetworkStats } from '@/types/analytics'

export interface AnalyticsData {
  workspace: {
    id: string
    name: string
    active_members: number
    total_members: number
  }
  campaigns: {
    total: number
    active: number
    completed: number
    created_in_period: number
  }
  content: {
    drafts_created: number
    events_scheduled: number
    events_published: number
    events_failed: number
  }
  assets: {
    total: number
    uploaded_in_period: number
    by_type: Record<string, number>
  }
  amplification: {
    posts: number
    total_participants: number
  }
  ai_usage: {
    total_requests: number
    total_tokens: number
    total_cost_cents: number
  }
  linkedin: {
    total_posts: number
    total_impressions: number
    total_likes: number
    total_comments: number
    total_shares: number
    total_engagement: number
    engagement_rate: number
  }
  networks: NetworkStats[]
  content_by_day: Array<{ date: string; count: number }>
  top_posts: Array<{
    id: string
    title: string
    content_preview: string
    platform: string
    scheduled_for: string
    published_by: { id: string; display_name: string }
    impressions: number
    likes: number
    comments: number
    shares: number
    engagement: number
    engagement_rate: number
  }>
  /**
   * The same figures for the window of the same length before this one. Only
   * what can be counted back: campaign and member counts are counts of now.
   * null for all time.
   */
  previous_period: {
    start_date: string
    end_date: string
    content: AnalyticsData['content']
    ai_usage: AnalyticsData['ai_usage']
  } | null
}

export const analyticsApi = {
  async get(workspaceId: string, period?: string): Promise<AnalyticsData> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/analytics`, {
      params: period ? { period } : undefined,
    })
    return response.data.data || response.data
  },
}
