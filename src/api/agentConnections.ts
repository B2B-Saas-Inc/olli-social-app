import { apiClient } from './client'

export interface AgentConnection {
  id: string
  client_name: string
  connected_at: string
  last_used_at: string | null
}

/** What an assistant sends when it asks a person for access (OAuth 2.1 with PKCE). */
export interface AgentAuthorizationRequest {
  client_id: string
  redirect_uri: string
  code_challenge: string
  code_challenge_method: string
  response_type?: string
  state?: string
  resource?: string
}

export interface AgentAuthorizationPreview {
  client_name: string
  client_uri: string | null
  redirect_host: string
  user_email: string
}

export const agentConnectionsApi = {
  async list(): Promise<AgentConnection[]> {
    const response = await apiClient.get<{ data: { id: string; attributes: Omit<AgentConnection, 'id'> }[] }>(
      '/profile/agent_connections'
    )
    return response.data.data.map((row) => ({ ...row.attributes, id: row.id }))
  },

  async disconnect(id: string): Promise<void> {
    await apiClient.delete(`/profile/agent_connections/${id}`)
  },

  async preview(request: AgentAuthorizationRequest): Promise<AgentAuthorizationPreview> {
    const response = await apiClient.get<{ data: AgentAuthorizationPreview }>('/oauth/authorization', { params: request })
    return response.data.data
  },

  /** Records the person's answer and returns where to send them back to. */
  async decide(request: AgentAuthorizationRequest, approve: boolean): Promise<string> {
    const response = await apiClient.post<{ data: { redirect_to: string } }>('/oauth/authorization', { ...request, approve })
    return response.data.data.redirect_to
  },
}
