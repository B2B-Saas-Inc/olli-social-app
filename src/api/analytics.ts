import { apiClient } from './client'

export interface AnalyticsData {
  active_campaigns: number
  total_drafts: number
  published_count: number
  total_assets: number
  ai_requests: number
  ai_tokens_used: number
  ai_cost_cents: number
  ai_usage_by_feature: Record<string, number>
  assets_by_type: Record<string, number>
  linkedin: {
    total_impressions: number
    total_likes: number
    total_comments: number
    total_shares: number
    engagement_rate: number
  } | null
  content_by_day: Array<{ date: string; count: number }>
  top_posts: Array<{
    id: string
    title: string
    platform: string
    impressions: number
    engagement_rate: number
    scheduled_for: string
  }>
}

export const analyticsApi = {
  async get(workspaceId: string, period?: string): Promise<AnalyticsData> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/analytics`, {
      params: period ? { period } : undefined,
    })
    return response.data.data || response.data
  },
}
