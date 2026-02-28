import { apiClient } from './client'
import type { PlanFeaturesResponse } from '@/types'

export const planFeaturesApi = {
  async getFeatures(workspaceId: string): Promise<PlanFeaturesResponse> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/plan_features`)
    return response.data.data || response.data
  },

  async checkQuota(
    workspaceId: string,
    feature: string
  ): Promise<{
    has_quota: boolean
    remaining: number
    limit: number
    used: number
    percentage: number
  }> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/usage/check`, {
      params: { feature },
    })
    return response.data.data || response.data
  },

  async trackUsage(
    workspaceId: string,
    data: {
      feature: string
      amount: number
      unit?: string
    }
  ): Promise<void> {
    await apiClient.post(`/workspaces/${workspaceId}/usage/track`, data)
  },
}
