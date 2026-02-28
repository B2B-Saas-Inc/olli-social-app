import { apiClient } from './client'

export interface LinkedInAnalyticsSummary {
  connected: boolean
  summary: {
    total_posts: number
    total_impressions: number
    total_likes: number
    total_comments: number
    total_shares: number
    total_clicks: number
    total_engagement: number
    engagement_rate: number
  }
  top_posts: Array<{
    id: string
    title: string
    content_preview: string
    scheduled_for: string
    impressions: number
    likes: number
    comments: number
    shares: number
    clicks: number
    engagement_rate: number
  }>
  daily_trend: Array<{
    date: string
    impressions: number
    engagement: number
    posts_count: number
  }>
  by_user: Array<{
    user_id: string
    display_name: string
    photo_url: string | null
    posts_count: number
    total_impressions: number
    total_engagement: number
  }>
}

export const linkedinAnalyticsApi = {
  async get(workspaceId: string, period?: string): Promise<LinkedInAnalyticsSummary> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/integrations/linkedin/analytics`,
      { params: period ? { period } : undefined }
    )
    return response.data.data || response.data
  },
}
