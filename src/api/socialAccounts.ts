import { apiClient, unwrapResources } from './client'
import type { CalendarEvent, SocialAccount, SocialPlatform } from '@/types'

export interface SocialAccountsResponse {
  slackAmplification?: { default_message: string }
  accounts: SocialAccount[]
  configured: Record<SocialPlatform, boolean>
  /** Networks with several company pages connected and none chosen yet. */
  companyPagesNeeded: SocialPlatform[]
  /** Each network's text limit, from the publishing service's rules. */
  textLimits?: Partial<Record<SocialPlatform, number>>
}

export interface EngagementInput {
  target_id: string
  actor_id: string
  kind: 'like' | 'comment' | 'repost'
  body: string
  delay_minutes: number
}

export interface CreateSocialPostInput {
  social_account_ids: string[]
  slack_amplification?: { team_id: string; channel_id: string; message: string }
  engagements?: EngagementInput[]
  content: string
  /** ISO 8601 with offset. Leave out to publish now. */
  scheduled_for?: string
  media_asset_id?: string
  /** Every file, in order; wins over media_asset_id. */
  media_items?: import('@/lib/composer').MediaItem[]
  campaign_id?: string
  /** What one network gets instead of content and media_asset_id. */
  versions?: Partial<Record<SocialPlatform, import('@/lib/composer').SentVersion>>
  /** Short links for the post; shorten left out follows the workspace. */
  link_settings?: import('@/lib/shortLinks').LinkChoice
  /** The drafts the post was staged from; a waiting agent draft is approved by going out. */
  draft_ids?: string[]
}

export const socialAccountsApi = {
  /** Where a new post can go. includeAll adds the company pages not chosen, for Settings. */
  async list(workspaceId: string, { includeAll = false } = {}): Promise<SocialAccountsResponse> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/social_accounts`, {
      params: includeAll ? { include_all: true } : undefined,
    })
    return {
      slackAmplification: response.data.meta.slack_amplification ?? undefined,
      accounts: response.data.data,
      configured: response.data.meta.configured,
      companyPagesNeeded: response.data.meta.company_pages_needed ?? [],
      textLimits: response.data.meta.text_limits ?? undefined,
    }
  },

  /** accountId null means this workspace publishes as no company page on that network. */
  async setCompanyPage(workspaceId: string, platform: SocialPlatform, accountId: string | null): Promise<void> {
    await apiClient.put(`/workspaces/${workspaceId}/social_accounts/company_page`, {
      platform,
      social_account_id: accountId,
    })
  },

  async setAccountType(workspaceId: string, accountId: string, accountType: SocialAccount['account_type']): Promise<void> {
    await apiClient.patch(`/workspaces/${workspaceId}/social_accounts/${accountId}`, { account_type: accountType })
  },

  async authorizeUrl(
    workspaceId: string,
    platform: SocialPlatform,
    accountType?: SocialAccount['account_type']
  ): Promise<string> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/${platform}/authorize`, {
      params: accountType ? { account_type: accountType } : undefined,
    })
    return response.data.data.authorize_url
  },

  async disconnect(workspaceId: string, integrationId: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/social_connections/${integrationId}`)
  },

  async refresh(workspaceId: string, integrationId: string): Promise<void> {
    await apiClient.post(`/workspaces/${workspaceId}/social_connections/${integrationId}/refresh`)
  },

  /** The new events, and any outside-posting-window warning (spec 8.5). */
  async createPost(workspaceId: string, input: CreateSocialPostInput): Promise<{ events: CalendarEvent[]; warnings: { code: string; message: string }[] }> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/social_posts`, input)
    return { events: unwrapResources<Omit<CalendarEvent, 'id'>>(response.data.data), warnings: response.data.meta?.warnings ?? [] }
  },
}
