import { apiClient, unwrapResource, unwrapResources } from './client'
import type {
Workspace, CreateWorkspaceInput, UpdateWorkspaceInput,
WorkspaceMembership, WorkspaceInvitation, InviteMemberInput,
Team, PaginationMeta, Integration,
} from '@/types'

export const workspacesApi = {
async list(): Promise<{ workspaces: Workspace[]; meta?: PaginationMeta }> {
const response = await apiClient.get('/workspaces')
return {
workspaces: unwrapResources(response.data.data),
meta: response.data.meta,
}
},

async get(id: string): Promise<Workspace> {
const response = await apiClient.get(`/workspaces/${id}`)
return unwrapResource(response.data.data)
},

async create(data: CreateWorkspaceInput): Promise<Workspace> {
const response = await apiClient.post('/workspaces', { workspace: data })
return unwrapResource(response.data.data)
},

async update(id: string, data: UpdateWorkspaceInput, logoFile?: File): Promise<Workspace> {
if (logoFile) {
  const formData = new FormData()
  formData.append('logo_attachment', logoFile)
  Object.entries(data).forEach(([key, value]) => {
    if (value !== undefined && key !== 'settings') {
      formData.append(`workspace[${key}]`, String(value))
    }
  })
  if (data.settings) {
    formData.append('workspace[settings]', JSON.stringify(data.settings))
  }
  const response = await apiClient.patch(`/workspaces/${id}`, formData, {
    headers: { 'Content-Type': 'multipart/form-data' },
  })
  return unwrapResource(response.data.data)
}
const response = await apiClient.put(`/workspaces/${id}`, { workspace: data })
return unwrapResource(response.data.data)
},

async destroy(id: string): Promise<void> {
await apiClient.delete(`/workspaces/${id}`)
},

// Memberships
async listMemberships(workspaceId: string): Promise<WorkspaceMembership[]> {
const response = await apiClient.get(`/workspaces/${workspaceId}/memberships`)
return unwrapResources(response.data.data)
},

async updateMembership(workspaceId: string, membershipId: string, role: string): Promise<WorkspaceMembership> {
const response = await apiClient.put(`/workspaces/${workspaceId}/memberships/${membershipId}`, {
membership: { role },
})
return unwrapResource(response.data.data)
},

async removeMembership(workspaceId: string, membershipId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/memberships/${membershipId}`)
},

// Invitations
async listInvitations(workspaceId: string): Promise<WorkspaceInvitation[]> {
const response = await apiClient.get(`/workspaces/${workspaceId}/invitations`)
return unwrapResources(response.data.data)
},

async createInvitation(workspaceId: string, data: InviteMemberInput): Promise<WorkspaceInvitation> {
const response = await apiClient.post(`/workspaces/${workspaceId}/invitations`, {
invitation: data,
})
return unwrapResource(response.data.data)
},

async deleteInvitation(workspaceId: string, invitationId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/invitations/${invitationId}`)
},

async resendInvitation(workspaceId: string, invitationId: string): Promise<void> {
await apiClient.post(`/workspaces/${workspaceId}/invitations/${invitationId}/resend`)
},

async acceptInvitation(workspaceId: string, invitationId: string): Promise<void> {
await apiClient.post(`/workspaces/${workspaceId}/invitations/${invitationId}/accept`)
},

async myTeams(workspaceId: string): Promise<Team[]> {
const response = await apiClient.get(`/workspaces/${workspaceId}/memberships/my_teams`)
return unwrapResources(response.data.data)
},

async listIntegrations(workspaceId: string): Promise<Integration[]> {
  const response = await apiClient.get(`/workspaces/${workspaceId}/integrations`)
  return unwrapResources(response.data.data || [])
},
}

