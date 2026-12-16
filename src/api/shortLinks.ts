import { apiClient } from './client'
import type { LinkChoice, ShortLinkSettings, UtmParameter, UtmSetting } from '@/lib/shortLinks'
import type { SocialPlatform } from '@/types'

/** What a domain is for: short links, or the root of the Link in bio page. Each has its own list. */
export type DomainPurpose = 'short_links' | 'bio_page'

export interface ShortLinkDomain {
  id: string
  hostname: string
  purpose: DomainPurpose
  status: 'pending_dns' | 'pending_certificate' | 'active' | 'failed' | 'retired'
  records: { type: 'CNAME' | 'TXT'; name: string; value: string }[]
  verified_at: string | null
  certificate_issued_at: string | null
  last_checked_at: string | null
  last_error: string | null
  created_at: string
}

export interface ShortLinkSettingsInput {
  shorten_by_default?: boolean
  domain_id?: string | null
  utm?: Partial<Record<UtmParameter, UtmSetting>>
}

export interface PreviewLinkInput {
  url: string
  platform: SocialPlatform
  link_settings?: LinkChoice
  campaign_id?: string
  social_account_id?: string
}

// Short links: the workspace's settings, UTM values, own domains and the links a post will use.
export const shortLinksApi = {
  async previewLink(workspaceId: string, input: PreviewLinkInput): Promise<{ short_url: string; target_url: string }> {
    const { data } = await apiClient.post(`/workspaces/${workspaceId}/short_links`, input)
    return data.data
  },

  async settings(workspaceId: string): Promise<ShortLinkSettings> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/short_link_settings`)
    return data.data
  },

  async updateSettings(workspaceId: string, input: ShortLinkSettingsInput): Promise<ShortLinkSettings> {
    const { data } = await apiClient.patch(`/workspaces/${workspaceId}/short_link_settings`, { short_link_settings: input })
    return data.data
  },

  async domains(workspaceId: string, purpose: DomainPurpose = 'short_links'): Promise<ShortLinkDomain[]> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/short_link_domains`, { params: { purpose } })
    return data.data
  },

  async addDomain(workspaceId: string, hostname: string, purpose: DomainPurpose = 'short_links'): Promise<ShortLinkDomain> {
    const { data } = await apiClient.post(`/workspaces/${workspaceId}/short_link_domains`, { hostname, purpose })
    return data.data
  },

  async checkDomain(workspaceId: string, id: string): Promise<ShortLinkDomain> {
    const { data } = await apiClient.post(`/workspaces/${workspaceId}/short_link_domains/${id}/check`)
    return data.data
  },

  async removeDomain(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/short_link_domains/${id}`)
  },
}
