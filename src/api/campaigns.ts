import { apiClient, unwrapResource, unwrapResources, unwrapResourceWithIncluded, unwrapResourcesWithIncluded } from './client'
import type { Campaign, CreateCampaignInput, UpdateCampaignInput, CampaignFilters, PaginationMeta, CampaignAssignment } from '@/types'

export const campaignsApi = {
async list(workspaceId: string, filters?: CampaignFilters): Promise<{ campaigns: Campaign[]; meta?: PaginationMeta }> {
const response = await apiClient.get(`/workspaces/${workspaceId}/campaigns`, { params: filters })
return {
campaigns: unwrapResourcesWithIncluded<Campaign>(response.data.data, response.data.included),
meta: response.data.meta,
}
},

async get(workspaceId: string, campaignId: string): Promise<Campaign> {
const response = await apiClient.get(`/workspaces/${workspaceId}/campaigns/${campaignId}`)
return unwrapResourceWithIncluded<Campaign>(response.data.data, response.data.included)
},

async create(workspaceId: string, data: CreateCampaignInput): Promise<Campaign> {
const response = await apiClient.post(`/workspaces/${workspaceId}/campaigns`, { campaign: data })
return unwrapResourceWithIncluded<Campaign>(response.data.data, response.data.included)
},

async update(workspaceId: string, campaignId: string, data: UpdateCampaignInput): Promise<Campaign> {
const response = await apiClient.patch(`/workspaces/${workspaceId}/campaigns/${campaignId}`, { campaign: data })
return unwrapResourceWithIncluded<Campaign>(response.data.data, response.data.included)
},

async destroy(workspaceId: string, campaignId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/campaigns/${campaignId}`)
},

// Assignments
async listAssignments(workspaceId: string, campaignId: string): Promise<CampaignAssignment[]> {
const response = await apiClient.get(`/workspaces/${workspaceId}/campaigns/${campaignId}/assignments`)
return unwrapResources(response.data.data)
},

async createAssignment(workspaceId: string, campaignId: string, userId: string): Promise<CampaignAssignment> {
const response = await apiClient.post(`/workspaces/${workspaceId}/campaigns/${campaignId}/assignments`, {
assignment: { user_id: userId },
})
return unwrapResource(response.data.data)
},

async deleteAssignment(workspaceId: string, campaignId: string, assignmentId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/campaigns/${campaignId}/assignments/${assignmentId}`)
},
}

