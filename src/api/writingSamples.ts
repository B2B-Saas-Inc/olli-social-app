import { apiClient, unwrapResource, unwrapResources } from './client'

// ── Types ──

export type WritingSamplePlatform = 'linkedin' | 'twitter' | 'x' | 'other' | null

export interface WritingSample {
  id: string
  user_id: string
  workspace_id: string
  title: string
  content: string
  platform: WritingSamplePlatform
  created_at: string
  updated_at: string
}

export interface CreateWritingSampleInput {
  title: string
  content: string
  platform?: WritingSamplePlatform
}

// ── API ──

export const writingSamplesApi = {
  async list(workspaceId: string): Promise<WritingSample[]> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/writing_samples`,
    )
    if (response.data.data && Array.isArray(response.data.data) && response.data.data[0]?.attributes) {
      return unwrapResources<WritingSample>(response.data.data)
    }
    return response.data.data ?? response.data
  },

  async create(
    workspaceId: string,
    data: CreateWritingSampleInput,
  ): Promise<WritingSample> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/writing_samples`,
      { writing_sample: data },
    )
    if (response.data.data?.attributes) {
      return unwrapResource<WritingSample>(response.data.data)
    }
    return response.data.data ?? response.data
  },

  async destroy(workspaceId: string, sampleId: string): Promise<void> {
    await apiClient.delete(
      `/workspaces/${workspaceId}/writing_samples/${sampleId}`,
    )
  },
}
