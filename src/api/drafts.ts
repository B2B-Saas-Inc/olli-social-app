import { apiClient, unwrapResource, unwrapResources } from './client'
import type { Draft, CreateDraftInput, UpdateDraftInput, DraftFilters, PaginationMeta } from '@/types'

export const draftsApi = {
async list(workspaceId: string, filters?: DraftFilters): Promise<{ drafts: Draft[]; meta?: PaginationMeta }> {
const response = await apiClient.get(`/workspaces/${workspaceId}/drafts`, { params: filters })
return {
drafts: unwrapResources(response.data.data),
meta: response.data.meta,
}
},

async get(workspaceId: string, draftId: string): Promise<Draft> {
const response = await apiClient.get(`/workspaces/${workspaceId}/drafts/${draftId}`)
// The campaign is a relationship; without its id, a post published from the draft would lose it.
const resource = response.data.data
return { ...unwrapResource<Draft>(resource), campaign_id: resource.relationships?.campaign?.data?.id ?? null }
},

async create(workspaceId: string, data: CreateDraftInput): Promise<Draft> {
const response = await apiClient.post(`/workspaces/${workspaceId}/drafts`, { draft: data })
return unwrapResource(response.data.data)
},

async update(workspaceId: string, draftId: string, data: UpdateDraftInput): Promise<Draft> {
const response = await apiClient.put(`/workspaces/${workspaceId}/drafts/${draftId}`, { draft: data })
return unwrapResource(response.data.data)
},

async destroy(workspaceId: string, draftId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/drafts/${draftId}`)
},

async publishNow(
  workspaceId: string,
  draftId: string,
  data: { integration_id: string; author_type: 'personal' | 'organization' }
): Promise<{ calendar_event_id: string; status: string }> {
  const response = await apiClient.post(
    `/workspaces/${workspaceId}/drafts/${draftId}/publish_now`,
    data
  )
  return response.data.data
},

async schedulePublish(
  workspaceId: string,
  draftId: string,
  data: {
    integration_id: string
    author_type: 'personal' | 'organization'
    scheduled_for: string
  }
): Promise<{ calendar_event_id: string; scheduled_for: string }> {
  const response = await apiClient.post(
    `/workspaces/${workspaceId}/drafts/${draftId}/schedule`,
    data
  )
  return response.data.data
},
}

