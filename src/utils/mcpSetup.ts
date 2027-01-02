// What a person pastes to connect the Olli MCP server
// (B2B-Saas-Inc/olli-social-mcp). The version range keeps older Node releases
// from falling back to 0.2.0, whose default API address was not ours.
export const MCP_PACKAGE = '@b2b-saas-inc/olli-mcp-server@^0.5.0'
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

// The hosted server: nothing to install and no key, the person signs in to
// Olli when the assistant first connects.
export const MCP_REMOTE_URL = 'https://mcp.ollisocial.com/mcp'

export const MCP_REMOTE_CLAUDE_CODE_COMMAND = `claude mcp add --transport http olli ${MCP_REMOTE_URL}`

export const MCP_REMOTE_JSON_CONFIG = JSON.stringify({ mcpServers: { olli: { type: 'http', url: MCP_REMOTE_URL } } }, null, 2)

// Olli's page in Claude's directory. A build can point somewhere else.
export const CLAUDE_LISTING_URL: string = import.meta.env?.VITE_CLAUDE_PLUGIN_URL || 'https://claude.ai/directory/olli-social'

// Olli's plugin (the connector plus its commands) in each assistant's gallery.
// ChatGPT's listing address can be set at build time once it is published;
// until then the link opens the gallery itself.
export const AGENT_GALLERIES = [
  {
    id: 'claude',
    name: 'Claude',
    description: 'Adds Olli to Claude with commands for posts, scheduling, campaigns and teams.',
    url: CLAUDE_LISTING_URL,
  },
  {
    id: 'chatgpt',
    name: 'ChatGPT',
    description: 'Adds Olli to ChatGPT, with the same commands.',
    url: import.meta.env?.VITE_CHATGPT_PLUGIN_URL || 'https://chatgpt.com/plugins',
  },
] as const
