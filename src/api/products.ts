import { apiClient, unwrapResource, unwrapResources } from './client'
import type { Product, CreateProductInput, PaginationMeta } from '@/types'

export const productsApi = {
  async list(workspaceId: string): Promise<{ products: Product[]; meta?: PaginationMeta }> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/products`)
    return {
      products: unwrapResources(response.data.data),
      meta: response.data.meta,
    }
  },

  async get(workspaceId: string, productId: string): Promise<Product> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/products/${productId}`)
    return unwrapResource(response.data.data)
  },

  async create(workspaceId: string, data: CreateProductInput): Promise<Product> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/products`, { product: data })
    return unwrapResource(response.data.data)
  },

  async update(workspaceId: string, productId: string, data: Partial<CreateProductInput>): Promise<Product> {
    const response = await apiClient.patch(`/workspaces/${workspaceId}/products/${productId}`, { product: data })
    return unwrapResource(response.data.data)
  },

  async destroy(workspaceId: string, productId: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/products/${productId}`)
  },
}
