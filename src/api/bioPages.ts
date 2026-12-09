import { apiClient } from './client'
import type { BioAnalytics, BioItemInput, BioPage, BioPageEnvelope, BioPageInput, BioProfile } from '@/lib/bioPages'

// Link in bio: the workspace's page, its links, and the numbers.
export const bioPagesApi = {
  async get(workspaceId: string): Promise<BioPageEnvelope> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/bio_page`)
    return data
  },

  async create(workspaceId: string, input: { handle: string; display_name?: string }): Promise<BioPage> {
    const { data } = await apiClient.post(`/workspaces/${workspaceId}/bio_page`, input)
    return data.data
  },

  async update(workspaceId: string, input: BioPageInput): Promise<BioPage> {
    const { data } = await apiClient.patch(`/workspaces/${workspaceId}/bio_page`, input)
    return data.data
  },

  async checkHandle(workspaceId: string, handle: string): Promise<{ handle: string; available: boolean; message: string | null }> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/bio_page/handle_check`, { params: { handle } })
    return data.data
  },

  async analytics(workspaceId: string, days: number): Promise<BioAnalytics> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/bio_page/analytics`, { params: { days } })
    return data.data
  },

  async profiles(workspaceId: string): Promise<BioProfile[]> {
    const { data } = await apiClient.get(`/workspaces/${workspaceId}/bio_page/profiles`)
    return data.data
  },

  async addItem(workspaceId: string, input: BioItemInput): Promise<BioPage> {
    const { data } = await apiClient.post(`/workspaces/${workspaceId}/bio_page/items`, input)
    return data.data
  },

  async updateItem(workspaceId: string, id: string, input: BioItemInput): Promise<BioPage> {
    const { data } = await apiClient.patch(`/workspaces/${workspaceId}/bio_page/items/${id}`, input)
    return data.data
  },

  async removeItem(workspaceId: string, id: string): Promise<BioPage> {
    const { data } = await apiClient.delete(`/workspaces/${workspaceId}/bio_page/items/${id}`)
    return data.data
  },

  async reorder(workspaceId: string, ids: string[]): Promise<BioPage> {
    const { data } = await apiClient.post(`/workspaces/${workspaceId}/bio_page/items/reorder`, { ids })
    return data.data
  },
}
