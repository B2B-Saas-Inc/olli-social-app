import { apiClient, unwrapResource, unwrapResources } from './client'
import type { PixelConfig, VisitorSession, VisitorStats, PaginationMeta } from '@/types'

export interface VisitorFilters {
  enriched?: 'true' | 'false'
  company?: string
  search?: string
  source?: string
  page?: number
  per_page?: number
}

export const pixelApi = {
  async listConfigs(workspaceId: string): Promise<PixelConfig[]> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/pixel_configs`)
    return unwrapResources(response.data.data)
  },

  async createConfig(
    workspaceId: string,
    data: { domain: string }
  ): Promise<PixelConfig> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/pixel_configs`, {
      pixel_config: data,
    })
    return unwrapResource(response.data.data)
  },

  async deleteConfig(workspaceId: string, configId: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/pixel_configs/${configId}`)
  },

  async getSnippet(
    workspaceId: string,
    configId: string
  ): Promise<{ snippet: string; pixel_id: string }> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/pixel_configs/${configId}/snippet`
    )
    return response.data
  },

  async listVisitors(
    workspaceId: string,
    filters?: VisitorFilters
  ): Promise<{ visitors: VisitorSession[]; meta?: PaginationMeta }> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/visitor_sessions`, {
      params: filters,
    })
    return {
      visitors: unwrapResources(response.data.data),
      meta: response.data.meta,
    }
  },

  async getVisitor(workspaceId: string, visitorId: string): Promise<VisitorSession> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/visitor_sessions/${visitorId}`
    )
    return unwrapResource(response.data.data)
  },

  async enrichVisitor(workspaceId: string, visitorId: string): Promise<void> {
    await apiClient.post(
      `/workspaces/${workspaceId}/visitor_sessions/${visitorId}/enrich`
    )
  },

  async getStats(workspaceId: string): Promise<VisitorStats> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/visitor_sessions/stats`
    )
    return response.data
  },
}
