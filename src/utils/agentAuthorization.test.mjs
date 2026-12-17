import { test } from 'node:test'
import assert from 'node:assert/strict'
import { parseAuthorizationRequest } from './agentAuthorization.ts'

test('reads a complete access request, keeping state and resource', () => {
  const request = parseAuthorizationRequest(
    '?response_type=code&client_id=abc&redirect_uri=https%3A%2F%2Fclaude.ai%2Fapi%2Fmcp%2Fauth_callback' +
      '&code_challenge=xyz&code_challenge_method=S256&state=s1&resource=https%3A%2F%2Fmcp.ollisocial.com%2Fmcp'
  )
  assert.deepEqual(request, {
    client_id: 'abc',
    redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
    code_challenge: 'xyz',
    code_challenge_method: 'S256',
    response_type: 'code',
    state: 's1',
    resource: 'https://mcp.ollisocial.com/mcp',
  })
})

test('is null when a required part is missing', () => {
  assert.equal(parseAuthorizationRequest('?client_id=abc&redirect_uri=https%3A%2F%2Fa.example'), null)
  assert.equal(parseAuthorizationRequest(''), null)
})
