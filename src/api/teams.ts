import { apiClient, unwrapResource, unwrapResources } from './client'
import type { Team, TeamMembership, CreateTeamInput } from '@/types'

export const teamsApi = {
async list(workspaceId: string): Promise<Team[]> {
const response = await apiClient.get(`/workspaces/${workspaceId}/teams`)
return unwrapResources(response.data.data)
},

async get(workspaceId: string, teamId: string): Promise<Team> {
const response = await apiClient.get(`/workspaces/${workspaceId}/teams/${teamId}`)
return unwrapResource(response.data.data)
},

async create(workspaceId: string, data: CreateTeamInput): Promise<Team> {
const response = await apiClient.post(`/workspaces/${workspaceId}/teams`, { team: data })
return unwrapResource(response.data.data)
},

async update(workspaceId: string, teamId: string, data: Partial<CreateTeamInput>): Promise<Team> {
const response = await apiClient.put(`/workspaces/${workspaceId}/teams/${teamId}`, { team: data })
return unwrapResource(response.data.data)
},

async destroy(workspaceId: string, teamId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/teams/${teamId}`)
},

// Team memberships
async listMembers(workspaceId: string, teamId: string): Promise<TeamMembership[]> {
const response = await apiClient.get(`/workspaces/${workspaceId}/teams/${teamId}/memberships`)
return unwrapResources(response.data.data)
},

async addMember(workspaceId: string, teamId: string, userId: string): Promise<TeamMembership> {
const response = await apiClient.post(`/workspaces/${workspaceId}/teams/${teamId}/memberships`, {
membership: { user_id: userId },
})
return unwrapResource(response.data.data)
},

async removeMember(workspaceId: string, teamId: string, membershipId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/teams/${teamId}/memberships/${membershipId}`)
},
}

