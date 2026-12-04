import { apiClient, unwrapResources } from './client'
import type { CalendarEvent, SocialAccount, SocialPlatform } from '@/types'

export interface SocialAccountsResponse {
  accounts: SocialAccount[]
  configured: Record<SocialPlatform, boolean>
}

export interface CreateSocialPostInput {
  social_account_ids: string[]
  content: string
  /** ISO 8601 with offset. Leave out to publish now. */
  scheduled_for?: string
  media_asset_id?: string
  campaign_id?: string
}

export const socialAccountsApi = {
  async list(workspaceId: string): Promise<SocialAccountsResponse> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/social_accounts`)
    return { accounts: response.data.data, configured: response.data.meta.configured }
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

  async createPost(workspaceId: string, input: CreateSocialPostInput): Promise<CalendarEvent[]> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/social_posts`, input)
    return unwrapResources<Omit<CalendarEvent, 'id'>>(response.data.data)
  },
}
