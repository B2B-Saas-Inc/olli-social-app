import { apiClient, unwrapResource, unwrapResources } from './client'
import type { RssFeed, RssFeedItem } from '@/types'

export const rssFeedsApi = {
  // ── Workspace feeds ──

  list(workspaceId: string): Promise<RssFeed[]> {
    return apiClient
      .get(`/workspaces/${workspaceId}/rss_feeds`)
      .then((r) => unwrapResources(r.data.data))
  },

  create(workspaceId: string, data: { url: string; name?: string }): Promise<RssFeed> {
    return apiClient
      .post(`/workspaces/${workspaceId}/rss_feeds`, { rss_feed: data })
      .then((r) => unwrapResource(r.data.data))
  },

  update(workspaceId: string, id: string, data: { name?: string }): Promise<RssFeed> {
    return apiClient
      .patch(`/workspaces/${workspaceId}/rss_feeds/${id}`, { rss_feed: data })
      .then((r) => unwrapResource(r.data.data))
  },

  destroy(workspaceId: string, id: string): Promise<void> {
    return apiClient.delete(`/workspaces/${workspaceId}/rss_feeds/${id}`).then(() => undefined)
  },

  sync(workspaceId: string, id: string): Promise<void> {
    return apiClient
      .post(`/workspaces/${workspaceId}/rss_feeds/${id}/sync`)
      .then(() => undefined)
  },

  // ── Feed items (compose gallery) ──

  listItems(workspaceId: string, params?: { page?: number; per_page?: number }): Promise<{ items: RssFeedItem[]; meta: { total_count: number; total_pages: number; page: number; per_page: number } }> {
    return apiClient
      .get(`/workspaces/${workspaceId}/rss_feed_items`, { params })
      .then((r) => ({ items: unwrapResources(r.data.data), meta: r.data.meta }))
  },

  // ── Campaign feed associations ──

  listCampaignFeeds(workspaceId: string, campaignId: string): Promise<RssFeed[]> {
    return apiClient
      .get(`/workspaces/${workspaceId}/campaigns/${campaignId}/rss_feeds`)
      .then((r) => unwrapResources(r.data.data))
  },

  addCampaignFeed(workspaceId: string, campaignId: string, rssFeedId: string): Promise<void> {
    return apiClient
      .post(`/workspaces/${workspaceId}/campaigns/${campaignId}/rss_feeds`, { rss_feed_id: rssFeedId })
      .then(() => undefined)
  },

  removeCampaignFeed(workspaceId: string, campaignId: string, rssFeedId: string): Promise<void> {
    return apiClient
      .delete(`/workspaces/${workspaceId}/campaigns/${campaignId}/rss_feeds/${rssFeedId}`)
      .then(() => undefined)
  },
}
