// What a person pastes to connect the Olli MCP server
// (B2B-Saas-Inc/olli-social-mcp). The version range keeps older Node releases
// from falling back to 0.2.0, whose default API address was not ours.
export const MCP_PACKAGE = '@b2b-saas-inc/olli-mcp-server@^0.3.0'
export const MCP_NODE_VERSION = '22.22.0'
const KEY_PLACEHOLDER = 'olli_sk_your_key_here'

// Claude Code reads a name that directly follows --env as another variable.
export const MCP_CLAUDE_CODE_COMMAND =
  `claude mcp add --env OLLI_API_KEY=${KEY_PLACEHOLDER} --transport stdio olli -- npx -y "${MCP_PACKAGE}"`

export const MCP_JSON_CONFIG = JSON.stringify(
  { mcpServers: { olli: { command: 'npx', args: ['-y', MCP_PACKAGE], env: { OLLI_API_KEY: KEY_PLACEHOLDER } } } },
  null,
  2
)
