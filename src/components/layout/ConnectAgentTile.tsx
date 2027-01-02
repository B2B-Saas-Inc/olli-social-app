import { useState } from 'react'
import { Link } from 'react-router-dom'
import { CopyIcon, ExternalLinkIcon, PlugIcon, StoreIcon } from '@olli-social/icons/react'
import toast from 'react-hot-toast'
import { cn } from '@/lib/utils'
import { navRowClass, RailTooltip } from './Sidebar'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { useAgentConnections, useDisconnectAgent } from '@/hooks/useAgentConnections'
import { useRole } from '@/hooks/useRole'
import {
  AGENT_GALLERIES,
  CLAUDE_LISTING_URL,
  MCP_CLAUDE_CODE_COMMAND,
  MCP_JSON_CONFIG,
  MCP_NODE_VERSION,
  MCP_REMOTE_CLAUDE_CODE_COMMAND,
  MCP_REMOTE_JSON_CONFIG,
  MCP_REMOTE_URL,
} from '@/utils/mcpSetup'

type Panel = 'direct' | 'gallery' | null

/** Sidebar row that offers the two ways to use Olli from an AI assistant. */
export function ConnectAgentTile({ collapsed = false }: { collapsed?: boolean }) {
  const [menuOpen, setMenuOpen] = useState(false)
  const [panel, setPanel] = useState<Panel>(null)

  const choose = (next: Panel) => {
    setMenuOpen(false)
    setPanel(next)
  }

  return (
    <li>
      <Popover open={menuOpen} onOpenChange={setMenuOpen}>
        <RailTooltip label="Connect with an agent" collapsed={collapsed}>
          <PopoverTrigger asChild>
            <button type="button" className={cn(navRowClass, collapsed && 'justify-center px-0')}>
              <PlugIcon size={16} className="shrink-0 text-icon-secondary" aria-hidden />
              <span className={cn('olli-nav-label', collapsed && 'sr-only')}>Connect with an agent</span>
            </button>
          </PopoverTrigger>
        </RailTooltip>
        <PopoverContent side="right" align="end" className="w-80 p-2">
          <p className="px-2 pb-2 pt-1 text-sm text-muted-foreground">
            Create, schedule and publish from Claude, ChatGPT or another AI assistant.
          </p>
          <Choice
            icon={<PlugIcon size={16} aria-hidden />}
            title="Connect directly with MCP"
            detail="Add Olli's MCP server to any assistant that supports MCP."
            onClick={() => choose('direct')}
          />
          <Choice
            icon={<StoreIcon size={16} aria-hidden />}
            title="Add from a plugin gallery"
            detail="Install Olli's plugin for Claude or ChatGPT, with ready-made commands."
            onClick={() => choose('gallery')}
          />
        </PopoverContent>
      </Popover>

      <Dialog open={panel === 'direct'} onOpenChange={(open) => !open && setPanel(null)}>
        <DialogContent className="max-h-[90vh] max-w-2xl overflow-y-auto">
          <DirectConnection onNavigate={() => setPanel(null)} />
        </DialogContent>
      </Dialog>

      <Dialog open={panel === 'gallery'} onOpenChange={(open) => !open && setPanel(null)}>
        <DialogContent className="max-w-lg">
          <Gallery />
        </DialogContent>
      </Dialog>
    </li>
  )
}

function Choice({ icon, title, detail, onClick }: { icon: React.ReactNode; title: string; detail: string; onClick: () => void }) {
  return (
    <button
      type="button"
      onClick={onClick}
      className="flex w-full items-start gap-3 rounded-md px-2 py-2 text-left hover:bg-muted focus-visible:bg-muted"
    >
      <span className="mt-0.5 shrink-0 text-icon-secondary">{icon}</span>
      <span className="min-w-0">
        <span className="block text-sm font-medium">{title}</span>
        <span className="block text-xs text-muted-foreground">{detail}</span>
      </span>
    </button>
  )
}

function Gallery() {
  return (
    <>
      <DialogHeader>
        <DialogTitle>Add Olli from a plugin gallery</DialogTitle>
        <DialogDescription>
          The plugin connects your assistant to Olli and adds commands such as new post, schedule posts, performance and
          plan a campaign. You sign in to Olli when you install it.
        </DialogDescription>
      </DialogHeader>
      <ul className="space-y-2">
        {AGENT_GALLERIES.map((gallery) => (
          <li key={gallery.id} className="flex items-center justify-between gap-4 rounded-md border p-3">
            <div className="min-w-0">
              <h3 className="text-sm font-semibold">{gallery.name}</h3>
              <p className="text-sm text-muted-foreground">{gallery.description}</p>
            </div>
            <Button asChild variant="outline" size="sm" className="shrink-0">
              <a href={gallery.url} target="_blank" rel="noreferrer">
                Open <ExternalLinkIcon size={14} className="ml-1" aria-hidden />
                <span className="sr-only">the {gallery.name} gallery in a new tab</span>
              </a>
            </Button>
          </li>
        ))}
      </ul>
      <p className="text-xs text-muted-foreground">Search the gallery for “Olli Social” if the link opens its front page.</p>
    </>
  )
}

function DirectConnection({ onNavigate }: { onNavigate: () => void }) {
  const { isAdmin } = useRole()

  return (
    <>
      <DialogHeader>
        <DialogTitle>Connect your AI assistant to Olli</DialogTitle>
        <DialogDescription>
          The Olli MCP server lets assistants such as Claude, ChatGPT and Cursor work with your posts, campaigns,
          calendar and teams. The assistant acts as you, with your role in each workspace.
        </DialogDescription>
      </DialogHeader>

      <Tabs defaultValue="hosted" className="min-w-0">
        <TabsList>
          <TabsTrigger value="hosted">Hosted</TabsTrigger>
          <TabsTrigger value="local">On your computer</TabsTrigger>
        </TabsList>

        <TabsContent value="hosted" className="space-y-5 text-sm">
          <p className="text-muted-foreground">
            Nothing to install and no key to copy. Choose your assistant, and it sends you to Olli to sign in and approve
            access.
          </p>
          <Tabs defaultValue="claude">
            <TabsList>
              <TabsTrigger value="claude">Claude</TabsTrigger>
              <TabsTrigger value="chatgpt">ChatGPT</TabsTrigger>
              <TabsTrigger value="claude-code">Claude Code</TabsTrigger>
              <TabsTrigger value="other">Other</TabsTrigger>
            </TabsList>
            <TabsContent value="claude" className="space-y-3">
              <p className="text-muted-foreground">Add Olli Social from Claude’s directory.</p>
              <Button asChild size="sm">
                <a href={CLAUDE_LISTING_URL} target="_blank" rel="noreferrer">
                  Add to Claude <ExternalLinkIcon size={14} className="ml-1" aria-hidden />
                  <span className="sr-only">(opens in a new tab)</span>
                </a>
              </Button>
              <p className="text-muted-foreground">
                To add it by hand, open Settings, Connectors, Add custom connector in Claude, and paste the server
                address below.
              </p>
            </TabsContent>
            <TabsContent value="chatgpt" className="text-muted-foreground">
              In ChatGPT, open Settings, Apps and connectors, turn on developer mode under Advanced settings, choose
              Create, and paste the server address below.
            </TabsContent>
            <TabsContent value="claude-code" className="space-y-2">
              <p className="text-muted-foreground">Run this in a terminal, then run /mcp in Claude Code to sign in.</p>
              <Snippet label="Claude Code command" text={MCP_REMOTE_CLAUDE_CODE_COMMAND} />
            </TabsContent>
            <TabsContent value="other" className="space-y-2">
              <p className="text-muted-foreground">Clients that read an MCP configuration file take this block.</p>
              <Snippet label="MCP configuration" text={MCP_REMOTE_JSON_CONFIG} />
            </TabsContent>
          </Tabs>
          <section aria-labelledby="mcp-server-address" className="space-y-2">
            <h3 id="mcp-server-address" className="font-semibold">Server address</h3>
            <Snippet label="Olli MCP server address" text={MCP_REMOTE_URL} />
          </section>
          <ConnectedAgents />
        </TabsContent>

        <TabsContent value="local" className="space-y-5 text-sm">
          <p className="text-muted-foreground">
            Runs the server on your computer with an API key. It needs Node.js {MCP_NODE_VERSION} or later.
          </p>
          <ol className="min-w-0 space-y-5">
            <li className="space-y-1">
              <h3 className="font-semibold">1. Create an API key</h3>
              <p className="text-muted-foreground">
                {isAdmin ? (
                  <>
                    Go to{' '}
                    <Link to="/settings?tab=profile" onClick={onNavigate} className="text-primary underline">
                      Settings, Profile, API Keys
                    </Link>
                    .{' '}
                  </>
                ) : (
                  'API keys are created by workspace admins. Ask one for a key, or use the hosted server. '
                )}
                Keys need a Team or Custom plan, and each key is shown only once. Treat it like a password.
              </p>
            </li>
            <li className="min-w-0 space-y-2">
              <h3 className="font-semibold">2. Add the server to your assistant</h3>
              <Tabs defaultValue="claude-code">
                <TabsList>
                  <TabsTrigger value="claude-code">Claude Code</TabsTrigger>
                  <TabsTrigger value="claude-desktop">Claude Desktop</TabsTrigger>
                  <TabsTrigger value="cursor">Cursor</TabsTrigger>
                </TabsList>
                <TabsContent value="claude-code" className="space-y-2">
                  <p className="text-muted-foreground">Run this in a terminal, with your key in place of the placeholder.</p>
                  <Snippet label="Claude Code command" text={MCP_CLAUDE_CODE_COMMAND} />
                </TabsContent>
                <TabsContent value="claude-desktop" className="space-y-2">
                  <p className="text-muted-foreground">
                    Open Settings, Developer, Edit Config, and add this to <code>claude_desktop_config.json</code>.
                  </p>
                  <Snippet label="Claude Desktop configuration" text={MCP_JSON_CONFIG} />
                </TabsContent>
                <TabsContent value="cursor" className="space-y-2">
                  <p className="text-muted-foreground">
                    Add this to <code>~/.cursor/mcp.json</code>. Other MCP clients take the same block.
                  </p>
                  <Snippet label="Cursor configuration" text={MCP_JSON_CONFIG} />
                </TabsContent>
              </Tabs>
            </li>
            <li className="space-y-1">
              <h3 className="font-semibold">3. Restart the assistant and try it</h3>
              <p className="text-muted-foreground">Ask it to “list my Olli workspaces”.</p>
            </li>
          </ol>
          <p className="text-xs text-muted-foreground">
            On your computer the server sends usage analytics to Olli's PostHog project. Add{' '}
            <code>OLLI_MCP_ANALYTICS=false</code> to its environment variables to turn that off.
          </p>
        </TabsContent>
      </Tabs>
    </>
  )
}

/** The assistants signed in through the hosted server, each with a way out. */
function ConnectedAgents() {
  const { data: connections = [], isError } = useAgentConnections()
  const disconnect = useDisconnectAgent()

  if (isError) return <p className="text-sm text-destructive">Could not load your connected assistants.</p>
  if (connections.length === 0) return null

  return (
    <section aria-labelledby="connected-agents" className="space-y-2">
      <h3 id="connected-agents" className="font-semibold">Connected assistants</h3>
      <ul className="divide-y rounded-md border">
        {connections.map((connection) => (
          <li key={connection.id} className="flex items-center justify-between gap-4 px-3 py-2">
            <div className="min-w-0">
              <p className="truncate font-medium">{connection.client_name}</p>
              <p className="text-xs text-muted-foreground">
                Connected {new Date(connection.connected_at).toLocaleDateString()}
                {connection.last_used_at && `, last used ${new Date(connection.last_used_at).toLocaleDateString()}`}
              </p>
            </div>
            <Button
              type="button"
              variant="outline"
              size="sm"
              disabled={disconnect.isPending}
              onClick={() =>
                disconnect.mutate(connection.id, {
                  onSuccess: () => toast.success(`${connection.client_name} disconnected`),
                  onError: () => toast.error('Could not disconnect. Try again.'),
                })
              }
            >
              Disconnect
            </Button>
          </li>
        ))}
      </ul>
    </section>
  )
}

function Snippet({ label, text }: { label: string; text: string }) {
  const copy = () => {
    navigator.clipboard.writeText(text)
      .then(() => toast.success('Copied to clipboard'))
      .catch(() => toast.error('Could not copy. Select the text instead.'))
  }

  return (
    <div className="min-w-0 space-y-2">
      <pre className="max-w-full overflow-x-auto rounded-md border bg-muted p-3 text-xs" tabIndex={0} aria-label={label}>
        <code>{text}</code>
      </pre>
      <Button type="button" variant="outline" size="sm" onClick={copy}>
        <CopyIcon size={14} className="mr-1" aria-hidden /> Copy
      </Button>
    </div>
  )
}
