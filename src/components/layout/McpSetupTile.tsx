import { useState } from 'react'
import { Link } from 'react-router-dom'
import { CopyIcon, PlugIcon } from '@olli-social/icons/react'
import { cn } from '@/lib/utils'
import { navRowClass, RailTooltip } from './Sidebar'
import toast from 'react-hot-toast'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle, DialogTrigger } from '@/components/ui/dialog'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { useRole } from '@/hooks/useRole'
import { MCP_CLAUDE_CODE_COMMAND, MCP_JSON_CONFIG, MCP_NODE_VERSION } from '@/utils/mcpSetup'

/** Sidebar row that explains how to connect an AI assistant to Olli over MCP. */
export function McpSetupTile({ collapsed = false }: { collapsed?: boolean }) {
  const { isAdmin } = useRole()
  const [open, setOpen] = useState(false)

  // API keys, which the setup needs, are created by workspace admins.
  if (!isAdmin) return null

  return (
    <Dialog open={open} onOpenChange={setOpen}>
      <li>
        <RailTooltip label="Connect via MCP" collapsed={collapsed}>
          <DialogTrigger asChild>
            <button type="button" className={cn(navRowClass, collapsed && 'justify-center px-0')}>
              <PlugIcon size={16} className="shrink-0 text-icon-secondary" aria-hidden />
              <span className={cn('olli-nav-label', collapsed && 'sr-only')}>Connect via MCP</span>
            </button>
          </DialogTrigger>
        </RailTooltip>
      </li>
      <DialogContent className="max-h-[90vh] max-w-2xl overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Connect your AI assistant to Olli</DialogTitle>
          <DialogDescription>
            The Olli MCP server lets assistants such as Claude and Cursor work with your campaigns, drafts and
            calendar. It runs on your computer and needs Node.js {MCP_NODE_VERSION} or later.
          </DialogDescription>
        </DialogHeader>

        <ol className="min-w-0 space-y-5 text-sm">
          <li className="space-y-1">
            <h3 className="font-semibold">1. Create an API key</h3>
            <p className="text-muted-foreground">
              Go to{' '}
              <Link to="/settings?tab=profile" onClick={() => setOpen(false)} className="text-primary underline">
                Settings, Profile, API Keys
              </Link>
              . Keys need a Team or Custom plan, and each key is shown only once. Treat it like a password.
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
          The server sends usage analytics to Olli's PostHog project. To turn that off, add{' '}
          <code>OLLI_MCP_ANALYTICS=false</code> to its environment variables.
        </p>
      </DialogContent>
    </Dialog>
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
