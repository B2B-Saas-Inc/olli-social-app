// ── JSONAPI response wrappers ──

export interface JsonApiResource<T> {
  id: string
  type: string
  attributes: T
  relationships?: Record<string, { data: JsonApiResourceIdentifier | JsonApiResourceIdentifier[] | null }>
}

export interface JsonApiResourceIdentifier {
  id: string
  type: string
}

export interface JsonApiResponse<T> {
  data: JsonApiResource<T>
}

export interface JsonApiListResponse<T> {
  data: JsonApiResource<T>[]
  meta?: PaginationMeta
}

export interface PaginationMeta {
  page: number
  per_page: number
  total_count: number
  total_pages: number
  /** Drafts list only: how many of the listed drafts have a publish time. */
  scheduled_count?: number
  /** Campaigns list only: how many of the listed campaigns are active. */
  active_count?: number
}

export interface ApiError {
  error: {
    code: string
    message: string
    details?: string[]
  }
}

// ── Domain types (attributes from serializers) ──

export interface User {
  id: string
  email: string
  display_name: string | null
  photo_url: string | null
  superadmin: boolean
  confirmed: boolean
  full_name: string | null
  job_title?: string | null
  ai_instructions?: string | null
  created_at: string
  updated_at: string
}

export interface Workspace {
  id: string
  name: string
  slug: string
  logo_url: string | null
  description: string | null
  domain: string | null
  domain_verified: boolean
  health_score: number | null
  settings: WorkspaceSettings
  industry: string | null
  company_size: string | null
  /** IANA name, for example Europe/London. Posting windows, goal weeks and streaks follow it. */
  time_zone: string
  suspended: boolean
  active_member_count: number
  current_plan_name: string | null
  owner?: User
  created_at: string
  updated_at: string
}

export interface WorkspaceMembership {
  id: string
  role: 'owner' | 'admin' | 'member'
  status: 'active' | 'inactive'
  joined_at: string | null
  user?: User
  workspace?: Workspace
  created_at: string
}

export interface WorkspaceInvitation {
  id: string
  email: string
  role: string
  token: string
  expires_at: string
  accepted_at: string | null
  expired: boolean
  inviter_name: string | null
  created_at: string
}

export interface Team {
  id: string
  name: string
  description?: string | null
  metadata?: Record<string, string>
  member_count: number
  members?: User[]
  created_at: string
  updated_at: string
}

export interface TeamMembership {
  id: string
  user?: User
  team?: Team
  created_at: string
}

export interface ProductMembership {
  id: string
  user?: { id: string; email: string; display_name: string | null; photo_url: string | null }
  created_at: string
}

export interface MessagingSnippet {
  text: string
  variables?: string[]
}

export type CampaignLengthType =
  | 'evergreen' | 'custom'
  | 'end_of_week' | 'end_of_month' | 'end_of_quarter' | 'end_of_year'
  | 'days'

export type CampaignPlatform = 'linkedin' | 'twitter' | 'instagram' | 'facebook' | 'tiktok' | 'slack'

export interface Campaign {
  id: string
  title: string
  description: string | null
  purpose: 'awareness' | 'engagement' | 'conversion' | 'nurture' | null
  status: 'draft' | 'active' | 'completed' | 'archived'
  campaign_length_type: CampaignLengthType
  campaign_duration_days: number | null
  messaging_snippets: MessagingSnippet[]
  platforms: CampaignPlatform[]
  tags: string[]
  start_date: string | null
  end_date: string | null
  assigned_user_count: number
  creator?: User
  teams?: Team[]
  products?: Product[]
  assigned_users?: User[]
  icps?: ICP[]
  industries?: Industry[]
  created_at: string
  updated_at: string
}

export interface CampaignAssignment {
  id: string
  user?: User
  campaign?: Campaign
  created_at: string
}

export interface Draft {
  newsletter_account_id?: string | null
  /** Filled in when one draft is loaded. */
  campaign_id?: string | null
  id: string
  content: string
  platform: string | null
  /** What differs for one network; see lib/composer.ts. */
  variants?: import('@/lib/composer').StoredVersions
  link_settings?: Partial<import('@/lib/shortLinks').LinkChoice> | null
  media_asset_id?: string | null
  /** Every file, in order. The first is media_asset_id. */
  media_items?: import('@/lib/composer').MediaItem[]
  fit_media_sizes?: boolean
  scheduled_for: string | null
  /**
   * 'waiting' when a held automation (spec 11.5) or the agents wrote it and no one has decided yet:
   * an admin approves an automation's draft, the author approves one the agents wrote.
   * 'rejected' drafts stay for their author to edit.
   */
  approval_state?: 'none' | 'waiting' | 'approved' | 'rejected'
  /** Why it was rejected, when someone said. */
  approval_note?: string | null
  approval_decided_at?: string | null
  approved_by_id?: string | null
  automation_run_id?: string | null
  /** The writer agent's run when agents wrote it; it keeps the other candidates. */
  agent_run_id?: string | null
  /** The time the scheduling agent suggests, with its reason. Nothing is scheduled from it. */
  schedule_suggestion?: import('@/utils/scheduleSuggestion').ScheduleSuggestion
  user?: User
  campaign?: Campaign
  created_at: string
  updated_at: string
}

export interface Asset {
  id: string
  name: string
  asset_type: 'image' | 'video' | 'link' | 'quote' | 'document'
  url: string
  thumbnail_url: string | null
  file_url: string | null
  file_format: string | null
  file_size_bytes: number | null
  file_size_mb?: number | null
  tags: string[]
  user?: User
  created_at: string
  updated_at: string
  /** Where thumbnail_url came from: a video's first frame, an uploaded cover or a link's og:image. */
  thumbnail_kind?: 'first_frame' | 'cover' | 'og_image' | null
  preview_status?: 'pending' | 'ready' | 'none' | 'failed' | null
  /** The main video this one is a size of. */
  rendition_of_id?: string | null
  width?: number | null
  height?: number | null
  duration?: number | null
  /** Every size of a merged video, main first. Empty for a file with one size. */
  renditions?: AssetRendition[]
}

export interface AssetRendition {
  id: string
  name: string
  main: boolean
  file_format: string | null
  file_size_bytes: number | null
  file_url: string | null
  thumbnail_url: string | null
  width: number | null
  height: number | null
  duration: number | null
}

export interface RecurrenceRule {
  frequency: 'daily' | 'weekly' | 'monthly'
  interval: number
  end_type: 'after_occurrences' | 'by_date' | 'never'
  occurrences?: number
  ends_on?: string
  days_of_week?: number[]
}

export interface CalendarEvent {
  id: string
  title: string
  content: string | null
  platform: string | null
  scheduled_for: string
  status: 'scheduled' | 'published' | 'failed' | 'publishing' | 'processing'
  youtube_options?: { visibility?: string; made_for_kids?: boolean; thumbnail_asset_id?: string | null }
  youtube_delivery?: { processing?: string; actual_visibility?: string; thumbnail?: string }
  /** True when the event posts to a social account at scheduled_for. */
  auto_publish: boolean
  social_account_id: string | null
  social_account: Pick<SocialAccount, 'id' | 'platform' | 'account_type' | 'name' | 'handle'> & { owner_id: string; avatar_url?: string | null } | null
  media_asset_id: string | null
  /** Every file, in order. The first is media_asset_id. */
  media_items?: import('@/lib/composer').MediaItem[]
  /** X only: the posts replying under content, in order. */
  thread_replies?: string[]
  /** How many posts of the thread X has accepted. */
  thread_posted_count?: number
  engagements?: { id: string; actor_name: string; kind: string; delay_minutes: number; status: string }[]
  external_post_url: string | null
  publish_error: string | null
  published_at: string | null
  creator?: { id: string; email: string; display_name: string | null; photo_url: string | null }
  assigned_to?: { id: string; email: string; display_name: string | null; photo_url: string | null }
  campaign?: Campaign
  created_at: string
  updated_at: string
  recurrence_series_id: string | null
  occurrence_index: number | null
  recurrence: RecurrenceRule | null
}

export interface Notification {
  id: string
  notification_type: string
  title: string
  body: string | null
  read_at: string | null
  data: Record<string, unknown> | null
  read: boolean
  created_at: string
}

export interface SupportTicket {
  id: string
  subject: string
  status: 'open' | 'in_progress' | 'resolved' | 'closed'
  message_count: number
  user?: User
  messages?: SupportTicketMessage[]
  created_at: string
  updated_at: string
}

export interface SupportTicketMessage {
  id: string
  body: string
  user?: User
  created_at: string
}

export interface SubscriptionPlan {
  id: string
  name: string
  slug: string
  stripe_price_id: string
  stripe_product_id: string
  annual_stripe_price_id: string | null
  annual_price_cents: number | null
  price_per_user_cents: number
  price_per_user_dollars: number
  features: string[]
  limits: Record<string, number>
  active: boolean
  free: boolean
  created_at: string
  updated_at: string
}

export type SocialPlatform = 'linkedin' | 'twitter' | 'facebook' | 'instagram' | 'threads' | 'bluesky' | 'youtube'

/** One place a post can go: a personal profile or a company page. */
export interface SocialAccount {
  youtube_visibilities?: string[]
  id: string
  integration_id: string
  platform: SocialPlatform
  account_type: 'personal' | 'organization'
  external_id: string
  engagement_actions?: ('like' | 'comment' | 'repost')[]
  /** Whether a new post may go here: false for a company page the workspace has not chosen. */
  destination: boolean
  name: string
  handle: string | null
  avatar_url: string | null
  owner: { id: string; name: string }
  mine: boolean
  needs_reconnect: boolean
}

export interface Integration {
  id: string
  user_id: string
  platform: SocialPlatform | 'slack'
  integration_type: string
  status: 'active' | 'inactive' | 'expired'
  scopes: string[]
  platform_settings: Record<string, unknown>
  connected_at: string | null
  last_sync_at: string | null
  token_expired: boolean
  token_expires_soon?: boolean
  platform_display_name?: string
  platform_user?: Record<string, unknown>
  capabilities?: string[]
  created_at: string
  updated_at: string
}

export interface Invoice {
  id: string
  stripe_invoice_id: string
  amount_cents: number
  amount_dollars: number
  status: 'draft' | 'open' | 'paid' | 'void' | 'uncollectible'
  period_start: string
  period_end: string
  paid_at: string | null
  invoice_url: string | null
  created_at: string
}

export interface AmplificationPost {
  id: string
  original_post_id: string
  platform: string
  metrics: Record<string, unknown>
  participant_count: number
  created_at: string
}

export interface VisitorSession {
  id: string
  visitor_id: string
  email: string | null
  company: string | null
  linkedin_url: string | null
  page_view_count: number
  first_seen_at: string
  last_seen_at: string
  enriched_at: string | null
  enriched: boolean
  referrer_source: string | null
  job_title: string | null
  enrichment_provider: string | null
  enrichment_data: Record<string, unknown>
  recent_page_views?: PageViewRecord[]
  created_at: string
}

export interface PageViewRecord {
  url: string
  referrer: string | null
  referrer_source: string | null
  visited_at: string
}

export interface VisitorStats {
  total_visitors: number
  social_visitors: number
  enriched_count: number
  by_source: Record<string, number>
}

export interface PixelConfig {
  id: string
  domain: string
  pixel_id: string
  is_active: boolean
  created_at: string
  updated_at: string
}

export interface OnboardingState {
  workspace_created: boolean
  profile_completed: boolean
  team_invited: boolean
  integration_connected: boolean
  first_campaign_created: boolean
  completed: boolean
}

export interface ChecklistItem {
  id: string
  key: string
  title: string
  description: string
  completed: boolean
  completed_at: string | null
}

export interface FeatureFlag {
  key: string
  enabled: boolean
}

export interface LeaderboardEntry {
  rank: number
  user: User
  score: number
  drafts_count: number
  published_count: number
  amplifications_count: number
}

export interface AnalyticsData {
  campaigns_count: number
  content_published: number
  team_activity: number
  ai_usage: number
  content_by_day: { date: string; count: number }[]
  asset_type_breakdown: { type: string; count: number }[]
}

export interface BillingUsage {
  members_used: number
  members_limit: number | null
  integrations_used: number
  integrations_limit: number | null
  drafts_used: number
  drafts_limit: number | null
  ai_requests_used: number
  ai_requests_limit: number | null
  total_tokens: number
}

export interface TeamMemberUsage {
  user_id: string
  display_name: string | null
  email: string
  role: string
  request_count: number
  total_tokens: number
}

export interface BillingInfo {
  current_plan: SubscriptionPlan | null
  subscription_status: string | null
  billing_interval: 'month' | 'year' | null
  stripe_customer_id: string | null
  current_period_start: string | null
  current_period_end: string | null
  cancel_at_period_end: boolean
  trial_ends_at: string | null
  usage: BillingUsage
  plans: SubscriptionPlan[]
  team_usage: TeamMemberUsage[]
}

// ── Phase 5: Inbox types ──

export interface Conversation {
  id: string
  participants: { name: string; linkedin_url?: string; avatar_url?: string }[]
  last_message: string
  last_message_at: string
  unread_count: number
}

export interface Message {
  id: string
  sender: { name: string; avatar_url?: string }
  content: string
  sent_at: string
}

// ── Phase 5: Avatar types ──

export interface AvatarConversation {
  id: string
  title: string | null
  updated_at: string
}

export interface AvatarMessage {
  id: string
  role: 'user' | 'assistant' | 'tool'
  content: string
  tool_name?: string
  tool_result?: unknown
  /** Recorded tool outcome; history sends this instead of the raw result. */
  outcome?: 'succeeded' | 'failed' | 'unknown'
  /** The writer agents run this tool call started; the chat shows its progress. */
  agent_run_id?: string
  created_at: string
}

export interface AvatarChatResponse {
  content: string
  conversation_id: string
  suggested_actions?: {
    type: string
    data: unknown
    description: string
  }[]
  executed_actions?: {
    action: string
    success: boolean
    error?: string
  }[]
  voice?: { audio_url?: string; duration?: number }
  suggested_follow_ups?: string[]
  metadata: {
    duration: number
    confidence: number
    timestamp: string
    actions_executed: number
  }
}

// ── Phase 5: Plan Features types ──

export interface PlanFeatures {
  ai_content_generation: boolean
  avatar_chat: boolean
  pixel_tracking: boolean
  linkedin_messaging: boolean
  x_publishing?: boolean
  branded_short_links?: boolean
  studio?: boolean
  remove_olli_signoff?: boolean
  bio_scheduling?: boolean
  max_bio_links?: number | null
  bio_analytics_days?: number | null
  advanced_analytics: boolean
  bulk_operations: boolean
  custom_integrations: boolean
  priority_support: boolean
  max_members: number | null
  max_ai_requests_per_month: number | null
  max_campaigns: number | null
}

export interface PlanUsage {
  members: number
  ai_requests_this_month: number
  ai_tokens_this_month: number
  campaigns: number
}

export type ModuleFlags = {
  amplify: boolean
  analytics: boolean
  incentives: boolean
  influencers: boolean
  leaderboard: boolean
  prospecting: boolean
  referrals: boolean
  social_inbox: boolean
  studio: boolean
  link_in_bio: boolean
  feed: boolean
  posting_windows: boolean
  automations: boolean
  comment_campaigns?: boolean
  goals: boolean
  'ai-agents'?: boolean
}

export interface PlanFeaturesResponse {
  plan: string
  features: PlanFeatures
  usage: PlanUsage
  flags: ModuleFlags
}

export interface QuotaStatus {
  has_quota: boolean
  remaining: number
  limit: number
  used: number
  reset_date: string
  is_near_limit: boolean
  is_at_limit: boolean
  feature_key: string
  percentage: number
  exceeded: boolean
  warnings: string[]
}

// ── Phase 5: ICP / Industry / Product ──

export interface ICP {
  id: string
  name: string
  description: string | null
  criteria: Record<string, unknown>
  created_at: string
  updated_at: string
}

export interface Industry {
  id: string
  name: string
  description: string | null
  criteria: Record<string, unknown>
  created_at: string
  updated_at: string
}

export interface ImportResult {
  imported: number
  errors: Array<{ name: string; message: string }>
}

export interface Product {
  id: string
  name: string
  description?: string | null
  metadata?: Record<string, string>
  created_at: string
  updated_at: string
}

// ── Phase 5: Social types ──

export interface SocialPost {
  id: string
  platform: string
  content: string
  published_at: string | null
  metrics: {
    likes: number
    comments: number
    shares: number
    impressions: number
  }
  author?: User
  created_at: string
}

export interface SocialAnalytics {
  total_posts: number
  total_impressions: number
  total_engagements: number
  engagement_rate: number
  posts_by_platform: { platform: string; count: number }[]
  engagement_by_day: { date: string; engagements: number }[]
}

export interface PostFilters extends PaginationParams {
  platform?: string
  start_date?: string
  end_date?: string
  search?: string
}

// ── Phase 5: Incentives ──

export interface Incentive {
  id: string
  member_name: string
  member_id: string
  achievement: string
  reward: string
  reward_value_cents: number
  date_awarded: string
  created_at: string
}

export interface IncentiveStats {
  total_rewards_given: number
  total_reward_value_cents: number
  active_incentives: number
  top_earner: { name: string; total_earned_cents: number } | null
}

// ── Phase 5: Influencer ──

export interface Influencer {
  id: string
  name: string
  platform: string
  followers: number
  engagement_rate: number
  status: 'active' | 'inactive'
  last_post_date: string | null
  created_at: string
  updated_at: string
}

// ── Input types ──

export interface LoginInput {
  email: string
  password: string
}

export interface SignupInput {
  email: string
  password: string
  password_confirmation: string
  display_name?: string
}

export interface CreateWorkspaceInput {
  name: string
  description?: string
}

export interface WorkspaceSettings {
  subscription_status?: string | null
  trial_end_date?: string | null
  ai_instructions?: string
  common_misspellings?: { wrong: string; correct: string }[]
  brand_block_list?: string[]
}

export interface UpdateWorkspaceInput {
  name?: string
  description?: string
  domain?: string
  industry?: string
  company_size?: string
  time_zone?: string
  logo_url?: string
  settings?: Partial<WorkspaceSettings>
}

export interface CreateCampaignInput {
  title: string
  description?: string
  purpose?: string
  status?: string
  campaign_length_type?: CampaignLengthType
  campaign_duration_days?: number
  messaging_snippets?: MessagingSnippet[]
  platforms?: CampaignPlatform[]
  tags?: string[]
  start_date?: string
  end_date?: string
  team_ids?: string[]
  product_ids?: string[]
  icp_ids?: string[]
  industry_ids?: string[]
}

export interface UpdateCampaignInput extends Partial<CreateCampaignInput> {}

export interface CreateDraftInput {
  content: string
  platform?: string
  variants?: import('@/lib/composer').StoredVersions
  link_settings?: import('@/lib/shortLinks').LinkChoice
  media_asset_id?: string | null
  media_items?: import('@/lib/composer').MediaItem[]
  fit_media_sizes?: boolean
  scheduled_for?: string
  campaign_id?: string
}

export interface UpdateDraftInput extends Partial<CreateDraftInput> {}

export interface CreateAssetInput {
  name: string
  asset_type: string
  url?: string
  file_format?: string
  file_size_bytes?: number
  tags?: string[]
}

export interface CreateCalendarEventInput {
  youtube_options?: CalendarEvent['youtube_options']
  title: string
  content?: string
  platform?: string
  scheduled_for: string
  status?: string
  campaign_id?: string
  assigned_to_id?: string
  recurrence?: RecurrenceRule
  /** Set to publish at scheduled_for. An empty string makes it a planning entry again. */
  social_account_id?: string
  media_asset_id?: string
  /** Every file, in order; wins over media_asset_id. */
  media_items?: import('@/lib/composer').MediaItem[]
  thread_replies?: string[]
}

export interface UpdateCalendarEventInput extends Partial<CreateCalendarEventInput> {}

export interface CreateSupportTicketInput {
  subject: string
  body: string
}

export interface CreateTicketMessageInput {
  body: string
}

export interface InviteMemberInput {
  email: string
  role: string
}

export interface CreateTeamInput {
  name: string
  description?: string
  metadata?: Record<string, string>
}

export interface PaginationParams {
  page?: number
  per_page?: number
}

export interface CampaignFilters extends PaginationParams {
  status?: string
  team_id?: string
  search?: string
  target_icps?: string[]
  target_industries?: string[]
  product_id?: string
  my_campaigns?: boolean
}

export interface DraftFilters extends PaginationParams {
  platform?: string
  search?: string
  campaign_id?: string
}

export interface AssetFilters extends PaginationParams {
  asset_type?: string
  search?: string
}

export interface CalendarEventFilters extends PaginationParams {
  start_date?: string
  end_date?: string
  platform?: string
  status?: string
  user_id?: string
  campaign_id?: string
}

export interface CreateICPInput {
  name: string
  description?: string
  criteria: Record<string, unknown>
}

export interface CreateIndustryInput {
  name: string
  description?: string
  criteria?: Record<string, unknown>
}

export interface CreateProductInput {
  name: string
  description?: string
  metadata?: Record<string, string>
}

export interface CreateIncentiveInput {
  member_id: string
  achievement: string
  reward: string
  reward_value_cents: number
}

export interface CreateInfluencerInput {
  name: string
  platform: string
  followers?: number
  engagement_rate?: number
  status?: 'active' | 'inactive'
}

// ── Domain Verification ──

export interface DomainVerificationStatus {
  verified: boolean
  token: string | null
  domain: string | null
  verified_at: string | null
  message?: string
}

// ── RSS Feeds ──

export interface RssFeed {
  id: string
  url: string
  name: string
  sync_status: 'idle' | 'pending' | 'syncing' | 'success' | 'error'
  last_synced_at: string | null
  error_message: string | null
  created_at: string
  updated_at: string
}

export interface RssFeedItem {
  id: string
  rss_feed_id: string
  asset_id: string | null
  guid: string
  url: string
  title: string
  description: string | null
  og_image_url: string | null
  published_at: string | null
  feed_name: string | null
  campaign_ids: string[]
  created_at: string
}

// ── API Keys ──

export interface ApiKey {
  id: string
  newsletter_workspace_id?: string | null
  name: string
  token_prefix: string
  last_used_at: string | null
  created_at: string
}

export interface CreateApiKeyResponse {
  data: { id: string; type: string; attributes: ApiKey }
  token: string
}

/** Who a post went out as: the account, or the company or person standing in for one. */
export interface PostedBy {
  name: string
  handle?: string | null
  avatar_url?: string | null
  account_type: 'personal' | 'organization'
}

/** A post's first file, for lists. */
export interface PostThumbnail {
  kind: 'image' | 'video'
  thumbnail_url: string | null
}
