import type { PostedBy, PostThumbnail } from './api'

// ── Extension & Chrome Extension types ──

export interface ExtensionToken {
  /** Only in the response that creates the token. */
  token?: string
  created_at: string
  expires_at: string
  last_used_at?: string | null
}

export interface ExtensionSnapshot {
  id: string
  snapshot_type: 'profile_views' | 'search_appearances' | 'ssi_score' | 'post_impressions' | 'audience_demographics' | 'follower_growth'
  data: Record<string, unknown>
  collected_at: string
}

// ── Post-level metrics ──

export interface PostMetrics {
  impression_count: number
  unique_impressions_count: number
  like_count: number
  comment_count: number
  share_count: number
  click_count: number
  engagement_rate: number
}

export interface PostAnalyticsEntry {
  id: string
  content_preview: string
  platform: string
  published_at: string | null
  impressions: number
  likes: number
  comments: number
  shares: number
  clicks: number
  /** Only YouTube, Facebook, Instagram, Threads and Reddit report views. */
  views?: number | null
  /** The post on its network, when Olli published it. */
  url?: string | null
  /** When its numbers were last read; null means never. */
  synced_at?: string | null
  /** Counts the network did not give for this post: show "No reading", not 0. */
  unread?: string[]
  /** Reddit only: what its Post Insights page showed when the post was last added. */
  insights?: {
    upvote_ratio?: number
    reposts?: number
    awards?: number
    top_countries?: { name: string; percent: number }[]
  } | null
  engagement_rate: number
  author?: { id: string; display_name: string | null; photo_url: string | null }
  posted_by?: PostedBy | null
  media?: PostThumbnail | null
  /** The Feed item holding the post's picture, when the post has no file of its own. */
  feed_item_id?: string | null
}

/** Totals for one network's published posts. impressions is impressions or, where the network counts views instead, views. */
export interface NetworkStats {
  platform: string
  posts: number
  posts_with_numbers: number
  impressions: number
  likes: number
  comments: number
  shares: number
  clicks: number
  engagement: number
  synced_at: string | null
  /** Counts read for none of these posts: show "No reading", not 0. */
  unread?: string[]
}

/** What Olli can read for one connected network, and why a number may be missing. */
export interface MetricsCoverage {
  platform: string
  sync: 'automatic' | 'manual'
  status: 'ok' | 'partial' | 'needs_permission' | 'not_on_plan' | 'failed'
  missing_permission: string | null
  message: string | null
  next_sync_at: string | null
  /** Metrics this network does not report for this workspace. */
  unavailable: string[]
}

export interface PostAnalyticsSummary {
  total_impressions: number
  total_likes: number
  total_comments: number
  total_shares: number
  total_engagement: number
  engagement_rate: number
  emv_usd: number
  /** null when no source has reported a count. */
  follower_count: number | null
  follower_delta: number | null
  networks: NetworkStats[]
  coverage: MetricsCoverage[]
  posts: PostAnalyticsEntry[]
  /** The totals for the window of the same length before this one; null for all time. */
  previous_period: (Pick<PostAnalyticsSummary, 'total_impressions' | 'total_likes' | 'total_comments' | 'total_shares' | 'total_engagement' | 'engagement_rate'> & {
    total_clicks: number
    start_date: string
    end_date: string
  }) | null
}

// ── Follower snapshots ──

export interface FollowerSnapshot {
  snapshot_date: string
  follower_count: number
  connection_count?: number
}

// ── Streaks & Achievements ──

export interface UserStreak {
  current_streak: number
  longest_streak: number
  last_active_date?: string | null
}

export interface UserAchievement {
  achievement_type: string
  earned_at: string
  metadata: Record<string, unknown>
}

export type AchievementType =
  | 'first_post'
  | 'ten_post_club'
  | 'fifty_post_club'
  | 'campaign_champion'
  | 'impressions_10k'
  | 'impressions_50k'
  | 'impressions_100k'
  | 'top_performer'
  | 'streak_champion'

// ── Enhanced Leaderboard ──

export interface EnhancedLeaderboardEntry {
  rank: number
  user: {
    id: string
    display_name: string | null
    photo_url: string | null
    email: string
  }
  score: number
  impressions: number
  emv_usd: number
  post_count: number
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
  }
  streak?: UserStreak
  achievements?: UserAchievement[]
}

// ── Campaign Metrics ──

export interface CampaignMetrics {
  total_posts: number
  total_impressions: number
  total_likes: number
  total_comments: number
  total_shares: number
  total_engagement: number
  engagement_rate: number
  emv_usd: number
  participating_members: number
  by_member: MemberContribution[]
  daily_impressions: Array<{ date: string; impressions: number }>
}

export interface MemberContribution {
  user_id: string
  display_name: string | null
  photo_url: string | null
  posts_count: number
  impressions: number
  engagement: number
  emv_usd: number
  pct_of_total: number
}

// ── Incentive Rewards & Points ──

export interface IncentiveReward {
  id: string
  name: string
  description?: string | null
  reward_type: string
  point_cost: number
  quantity_available?: number | null
  remaining?: number | null
  available: boolean
}

export interface UserPointBalance {
  total_earned: number
  total_redeemed: number
  available_points: number
}

export interface PointRedemption {
  id: string
  status: 'pending' | 'approved' | 'fulfilled' | 'rejected'
  points_spent: number
  reward: { id: string; name: string }
  user: { id: string; name: string }
  created_at: string
  approved_at?: string | null
  fulfilled_at?: string | null
  admin_notes?: string | null
}

export interface CreateRewardInput {
  name: string
  description?: string
  reward_type: string
  point_cost: number
  quantity_available?: number | null
}

// ── Tracked Profiles (VIPs & Influencers) ──

export interface TrackedProfile {
  id: string
  profile_type: 'vip' | 'influencer'
  display_name: string
  headline?: string | null
  photo_url?: string | null
  profile_url?: string | null
  linkedin_urn?: string | null
  linkedin_username?: string | null
  email?: string | null
  invite_status: 'pending' | 'invited' | 'connected' | 'declined'
  compensation_model: 'none' | 'per_post' | 'per_impression' | 'flat'
  compensation_rate: number
  estimated_compensation: number
  cached_metrics: Record<string, unknown>
  campaign_id?: string | null
  campaign_name?: string | null
  last_synced_at?: string | null
  created_at: string
  updated_at: string
}

export interface CreateTrackedProfileInput {
  profile_type: 'vip' | 'influencer'
  display_name: string
  linkedin_username?: string
  profile_url?: string
  email?: string
  compensation_model?: 'none' | 'per_post' | 'per_impression' | 'flat'
  compensation_rate?: number
  campaign_id?: string
}

// ── Employee reach on LinkedIn ──

/** One member's reach on their personal LinkedIn posts, read through their own LinkedIn connection. */
export interface EmployeeReachEntry {
  user: { id: string; display_name: string | null; photo_url: string | null }
  connection: 'connected' | 'reconnect' | 'not_connected'
  /** Personal LinkedIn posts published in the period. */
  posts: number
  /** Of those, posts whose impressions LinkedIn gave the author. */
  posts_read: number
  impressions: number
  members_reached: number
  clicks: number
  likes: number
  comments: number
  shares: number
  /** Across all their LinkedIn posts, native ones included, over the last 30 days. Null until read. */
  profile_impressions_30d: number | null
  profile_members_reached_30d: number | null
  followers: number | null
  last_read_at: string | null
  /** Why the last read failed (failed) or left numbers out. */
  problem: { message: string; failed: boolean; at?: string } | null
}
