import { apiClient } from './client'
import type { ApiKey, CreateApiKeyResponse, JsonApiListResponse, JsonApiResource } from '@/types'

function toApiKey(resource: JsonApiResource<ApiKey>): ApiKey {
  return { id: resource.id, ...resource.attributes }
}

export const apiKeysApi = {
  async list(): Promise<ApiKey[]> {
    const response = await apiClient.get<JsonApiListResponse<ApiKey>>('/profile/api_keys')
    return response.data.data.map(toApiKey)
  },

  async create(name: string): Promise<{ apiKey: ApiKey; token: string }> {
    const response = await apiClient.post<CreateApiKeyResponse>('/profile/api_keys', { name })
    return {
      apiKey: toApiKey(response.data.data),
      token: response.data.token,
    }
  },

  async revoke(id: string): Promise<void> {
    await apiClient.delete(`/profile/api_keys/${id}`)
  },
}
