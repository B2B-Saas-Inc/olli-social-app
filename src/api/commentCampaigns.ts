import { apiClient, unwrapResource, unwrapResources } from './client'
import type { PaginationMeta } from '@/types'
import type { Ask, CampaignInput, ContactStatus } from '@/utils/commentCampaigns'

export interface CommentCampaign extends CampaignInput {
  id: string
  enabled: boolean
  platform: 'facebook' | 'instagram' | null
  account_picture_url?: string | null
  account_name: string | null
  /** What stops it being turned on, in plain words. Empty when it is ready. */
  problems: string[]
  counts: { commented: number; delivered: number; waiting: number; failed: number }
}

export interface CampaignContact {
  id: string
  name: string | null
  status: ContactStatus
  /** null when Meta has not said. */
  followed: boolean | null
  error: string | null
  commented_at: string
  replied_at: string | null
  delivered_at: string | null
}

export interface AccountPost {
  id: string
  title: string
  url: string | null
}

export type { Ask, CampaignInput }

const base = (workspaceId: string) => `/workspaces/${workspaceId}/comment_campaigns`

export const commentCampaignsApi = {
  async list(workspaceId: string): Promise<CommentCampaign[]> {
    const response = await apiClient.get(base(workspaceId))
    return unwrapResources(response.data.data)
  },

  async save(workspaceId: string, id: string | null, input: CampaignInput): Promise<CommentCampaign> {
    const body = { comment_campaign: input }
    const response = id
      ? await apiClient.patch(`${base(workspaceId)}/${id}`, body)
      : await apiClient.post(base(workspaceId), body)
    return unwrapResource(response.data.data)
  },

  async remove(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`${base(workspaceId)}/${id}`)
  },

  async setEnabled(workspaceId: string, id: string, enabled: boolean): Promise<CommentCampaign> {
    const response = await apiClient.post(`${base(workspaceId)}/${id}/${enabled ? 'enable' : 'disable'}`)
    return unwrapResource(response.data.data)
  },

  async contacts(workspaceId: string, id: string, page: number): Promise<{ contacts: CampaignContact[]; meta: PaginationMeta }> {
    const response = await apiClient.get(`${base(workspaceId)}/${id}/contacts`, { params: { page, per_page: 25 } })
    return { contacts: unwrapResources(response.data.data), meta: response.data.meta }
  },

  async posts(workspaceId: string, accountId: string): Promise<AccountPost[]> {
    const response = await apiClient.get(`${base(workspaceId)}/posts`, { params: { social_account_id: accountId } })
    return response.data.data
  },
}
