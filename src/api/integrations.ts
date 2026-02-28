import { apiClient } from './client'
import type { Integration } from '@/types'

function unwrapIntegration(data: { id: string; attributes: Omit<Integration, 'id'> }): Integration {
return { id: data.id, ...data.attributes }
}

export const integrationsApi = {
// LinkedIn
linkedin: {
async authorizeUrl(workspaceId: string): Promise<string> {
const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/linkedin/authorize`)
return response.data.data?.authorize_url || response.data.authorize_url || response.data.url
},

async callback(workspaceId: string, code: string, state: string): Promise<Integration> {  
  const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/linkedin/callback`, {  
    params: { code, state },  
  })  
  return unwrapIntegration(response.data.data)  
},

async disconnect(workspaceId: string): Promise<void> {  
  await apiClient.delete(`/workspaces/${workspaceId}/integrations/linkedin/disconnect`)  
},

async sync(workspaceId: string): Promise<void> {  
  await apiClient.post(`/workspaces/${workspaceId}/integrations/linkedin/sync`)  
},

async organizations(workspaceId: string): Promise<unknown[]> {  
  const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/linkedin/organizations`)  
  return response.data.data || response.data  
},

async analytics(workspaceId: string): Promise<unknown> {
  const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/linkedin/analytics`)
  return response.data.data || response.data
},

async selectOrganization(workspaceId: string, orgId: string, orgName: string, orgLogoUrl?: string): Promise<void> {
  await apiClient.patch(`/workspaces/${workspaceId}/integrations/linkedin/select_organization`, {
    organization_id: orgId,
    organization_name: orgName,
    organization_logo_url: orgLogoUrl,
  })
},
},

// Slack
slack: {
async authorizeUrl(workspaceId: string): Promise<string> {
const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/slack/authorize`)
return response.data.data?.authorize_url || response.data.authorize_url || response.data.url
},

async callback(workspaceId: string, code: string, state: string): Promise<Integration> {  
  const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/slack/callback`, {  
    params: { code, state },  
  })  
  return unwrapIntegration(response.data.data)  
},

async disconnect(workspaceId: string): Promise<void> {  
  await apiClient.delete(`/workspaces/${workspaceId}/integrations/slack/disconnect`)  
},

async channels(workspaceId: string): Promise<unknown[]> {  
  const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/slack/channels`)  
  return response.data.data || response.data  
},  
},

// Twitter
twitter: {
async authorizeUrl(workspaceId: string): Promise<string> {
const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/twitter/authorize`)
return response.data.data?.authorize_url || response.data.authorize_url || response.data.url
},

async callback(workspaceId: string, code: string, state: string): Promise<Integration> {  
  const response = await apiClient.get(`/workspaces/${workspaceId}/integrations/twitter/callback`, {  
    params: { code, state },  
  })  
  return unwrapIntegration(response.data.data)  
},

async disconnect(workspaceId: string): Promise<void> {  
  await apiClient.delete(`/workspaces/${workspaceId}/integrations/twitter/disconnect`)  
},  
},
}

