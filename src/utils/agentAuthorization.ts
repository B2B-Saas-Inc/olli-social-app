import type { AgentAuthorizationRequest } from '@/api/agentConnections'

/**
 * The access request in an /oauth/authorize address, or null when a required
 * part is missing. The API checks every value; this only decides whether there
 * is a request to show.
 */
export function parseAuthorizationRequest(search: string): AgentAuthorizationRequest | null {
  const params = new URLSearchParams(search)
  const required = ['client_id', 'redirect_uri', 'code_challenge', 'code_challenge_method'] as const
  if (required.some((name) => !params.get(name))) return null

  const request: AgentAuthorizationRequest = {
    client_id: params.get('client_id')!,
    redirect_uri: params.get('redirect_uri')!,
    code_challenge: params.get('code_challenge')!,
    code_challenge_method: params.get('code_challenge_method')!,
    response_type: params.get('response_type') ?? 'code',
  }
  const state = params.get('state')
  const resource = params.get('resource')
  if (state) request.state = state
  if (resource) request.resource = resource
  return request
}
