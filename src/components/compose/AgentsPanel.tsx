import { useState } from 'react'
import toast from 'react-hot-toast'
import { formatDistanceToNowStrict } from 'date-fns'
import { ArrowLeft } from 'lucide-react'
import { AgentBriefForm } from '@/components/agents/AgentBriefForm'
import { AgentRunProgress } from '@/components/agents/AgentRunProgress'
import { Button } from '@/components/ui/button'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAgentRunList } from '@/hooks/useAgentRuns'
import { draftsApi } from '@/api/drafts'
import type { AgentBrief } from '@/api/agentRuns'
import type { StagedDraft } from '@/lib/stageDrafts'
import { agentRunNetworks, agentRunSummary } from '@/utils/agentRunSummary'
import { cn } from '@/lib/utils'

interface Props {
  /** Puts drafts in the editor as one post, each network's text on its tab. */
  onStage: (drafts: StagedDraft[], campaignId?: string | null) => void | Promise<void>
}

/**
 * Compose's "Agents" tab: a brief in, drafts out, each one opened into the editor.
 * Past runs stay listed, so leaving the page doesn't lose a run (owner feedback, 2026-12-17).
 */
export function AgentsPanel({ onStage }: Props) {
  const { workspaceId } = useWorkspace()
  const [runId, setRunId] = useState<string | null>(null)
  const [brief, setBrief] = useState<AgentBrief | undefined>()

  const open = async (draftIds: string[]) => {
    try {
      const drafts = await Promise.all(draftIds.map((id) => draftsApi.get(workspaceId, id)))
      await onStage(drafts.map((d) => ({
        id: d.id, platform: d.platform ?? null, content: d.content, media_asset_id: d.media_asset_id, media_items: d.media_items,
      })), drafts[0]?.campaign_id)
    } catch {
      toast.error(draftIds.length > 1 ? "Those drafts couldn't be opened." : "That draft couldn't be opened.")
    }
  }

  if (runId) {
    return (
      <div className="max-w-2xl space-y-3">
        <Button type="button" variant="ghost" size="sm" className="-ml-2 text-text-link" onClick={() => setRunId(null)}>
          <ArrowLeft className="mr-1 h-3.5 w-3.5" aria-hidden /> Brief and past runs
        </Button>
        <AgentRunProgress
          runId={runId}
          onOpenDraft={(id) => open([id])}
          onOpenAll={open}
          onReset={() => { setBrief(undefined); setRunId(null) }}
          onEditBrief={(input) => { setBrief(input); setRunId(null) }}
        />
      </div>
    )
  }

  return (
    <div className="max-w-2xl space-y-8">
      <AgentBriefForm key={brief ? 'edit' : 'new'} initial={brief} onStarted={(run) => { setBrief(undefined); setRunId(run.id) }} />
      <PastRuns onOpen={setRunId} />
    </div>
  )
}

function PastRuns({ onOpen }: { onOpen: (id: string) => void }) {
  const runs = useAgentRunList()

  if (runs.isLoading) return <p className="text-sm text-text-secondary">Loading past runs…</p>
  if (runs.isError) {
    return (
      <div className="flex items-center gap-3">
        <p className="text-sm text-status-negative-text">Past runs didn't load.</p>
        <Button variant="outline" size="sm" onClick={() => runs.refetch()}>Retry</Button>
      </div>
    )
  }
  if (!runs.data?.length) return null

  return (
    <section aria-labelledby="past-agent-runs" className="space-y-2">
      <h3 id="past-agent-runs" className="text-sm font-semibold text-text-primary">Past runs</h3>
      <ul className="divide-y divide-border-subtle border-y border-border-subtle">
        {runs.data.map((run) => {
          const writing = run.status === 'queued' || run.status === 'running'
          return (
            <li key={run.id}>
              <button
                type="button"
                onClick={() => onOpen(run.id)}
                className="flex w-full items-start justify-between gap-4 px-2 py-2.5 text-left text-sm hover:bg-fill-ghost-neutral-hover"
              >
                <span className="min-w-0">
                  <span className="block truncate text-text-primary">{run.input.goal}</span>
                  <span className="block text-xs text-text-secondary">
                    {agentRunNetworks(run)} · {formatDistanceToNowStrict(new Date(run.created_at), { addSuffix: true })}
                  </span>
                </span>
                <span className={cn('shrink-0 text-xs', run.status === 'failed' || run.status === 'halted'
                  ? 'text-status-negative-text' : writing ? 'text-text-primary' : 'text-text-secondary')}>
                  {agentRunSummary(run)}
                </span>
              </button>
            </li>
          )
        })}
      </ul>
    </section>
  )
}
