import { apiClient, unwrapResource, unwrapResources } from './client'
import type { Asset, CreateAssetInput, AssetFilters, PaginationMeta } from '@/types'

export const assetsApi = {
async list(workspaceId: string, filters?: AssetFilters): Promise<{ assets: Asset[]; meta?: PaginationMeta }> {
const response = await apiClient.get(`/workspaces/${workspaceId}/assets`, { params: filters })
return {
assets: unwrapResources(response.data.data),
meta: response.data.meta,
}
},

async get(workspaceId: string, assetId: string): Promise<Asset> {
const response = await apiClient.get(`/workspaces/${workspaceId}/assets/${assetId}`)
return unwrapResource(response.data.data)
},

async linkImage(workspaceId: string, url: string, signal: AbortSignal): Promise<Asset | null> {
const response = await apiClient.post(`/workspaces/${workspaceId}/assets/link_image`, { url }, { signal })
return response.status === 204 ? null : unwrapResource(response.data.data)
},

async create(workspaceId: string, data: CreateAssetInput): Promise<Asset> {
const response = await apiClient.post(`/workspaces/${workspaceId}/assets`, { asset: data })
return unwrapResource(response.data.data)
},

// Without this header the client's JSON default makes axios send the form as JSON, which drops the file.
async createWithFile(workspaceId: string, formData: FormData, onProgress?: (fraction: number) => void): Promise<Asset> {
const response = await apiClient.post(`/workspaces/${workspaceId}/assets`, formData, {
headers: { 'Content-Type': 'multipart/form-data' },
onUploadProgress: (event) => onProgress?.(event.progress ?? 0),
})
return unwrapResource(response.data.data)
},

async update(workspaceId: string, assetId: string, data: Partial<CreateAssetInput>): Promise<Asset> {
const response = await apiClient.put(`/workspaces/${workspaceId}/assets/${assetId}`, { asset: data })
return unwrapResource(response.data.data)
},

async destroy(workspaceId: string, assetId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/assets/${assetId}`)
},
}

