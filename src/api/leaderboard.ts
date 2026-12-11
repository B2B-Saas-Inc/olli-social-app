import { apiClient } from './client'

export interface LeaderboardEntry {
  rank: number
  user: {
    id: string
    display_name: string | null
    photo_url: string | null
    email: string
  }
  score: number
  trend: 'up' | 'down' | 'same'
  drafts_count: number
  published_count: number
  amplifications_count: number
  engagement_breakdown: {
    drafts: number
    published: number
    amplifications: number
    // Confirmed by the network (like 1, comment 2, repost 3 points)
    verified_amplifications?: number
    // Shares members reported by hand (1 point per post)
    self_reported_amplifications?: number
    linkedin_likes: number
    linkedin_comments: number
    linkedin_shares: number
    /** Impressions LinkedIn gave the member on their personal posts. */
    linkedin_impressions?: number
    linkedin_members_reached?: number
    /** One point per this many impressions. */
    impressions_per_point?: number
    /** The score split by source. */
    points?: { drafts: number; published: number; amplifications: number; linkedin: number }
  }
}

export const leaderboardApi = {
  async get(workspaceId: string, period?: string, teamId?: string): Promise<LeaderboardEntry[]> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/leaderboard`, {
      params: {
        ...(period ? { period } : {}),
        ...(teamId ? { team_id: teamId } : {}),
      },
    })
    return response.data.data || response.data
  },
}
