// Run with: npm test (Node 22.18 or later, which loads the .ts import directly)
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { MCP_CLAUDE_CODE_COMMAND, MCP_JSON_CONFIG } from './mcpSetup.ts'

test('the setup snippets name the published package and no real key', () => {
  const { mcpServers } = JSON.parse(MCP_JSON_CONFIG)
  assert.deepEqual(mcpServers.olli.args, ['-y', '@b2b-saas-inc/olli-mcp-server@^0.3.0'])
  assert.equal(mcpServers.olli.env.OLLI_API_KEY, 'olli_sk_your_key_here')
  assert.match(MCP_CLAUDE_CODE_COMMAND, /--env OLLI_API_KEY=\S+ --transport stdio olli -- npx -y "@b2b-saas-inc\/olli-mcp-server@\^0\.3\.0"$/)
})
