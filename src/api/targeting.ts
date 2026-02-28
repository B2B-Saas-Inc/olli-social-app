import { apiClient, unwrapResource, unwrapResources } from './client'
import type { ICP, Industry, CreateICPInput, CreateIndustryInput } from '@/types'

export const icpsApi = {
  async list(workspaceId: string): Promise<ICP[]> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/icps`)
    return unwrapResources(response.data.data)
  },

  async get(workspaceId: string, id: string): Promise<ICP> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/icps/${id}`)
    return unwrapResource(response.data.data)
  },

  async create(workspaceId: string, data: CreateICPInput): Promise<ICP> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/icps`, { icp: data })
    return unwrapResource(response.data.data)
  },

  async update(workspaceId: string, id: string, data: Partial<CreateICPInput>): Promise<ICP> {
    const response = await apiClient.patch(`/workspaces/${workspaceId}/icps/${id}`, { icp: data })
    return unwrapResource(response.data.data)
  },

  async destroy(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/icps/${id}`)
  },
}

export const industriesApi = {
  async list(workspaceId: string): Promise<Industry[]> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/industries`)
    return unwrapResources(response.data.data)
  },

  async create(workspaceId: string, data: CreateIndustryInput): Promise<Industry> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/industries`, { industry: data })
    return unwrapResource(response.data.data)
  },

  async destroy(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/industries/${id}`)
  },
}
