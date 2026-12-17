import { Link } from 'react-router-dom'
import { Button } from '@/components/ui/button'
import { useAgentRun } from '@/hooks/useAgentRuns'
import { NETWORK_NAMES, isFinished, type AgentNetwork, type AgentRunOutput, type AgentRunStep } from '@/api/agentRuns'

const STEP_WORDS: Record<AgentRunStep['status'], string> = {
  queued: 'waiting',
  running: 'writing',
  succeeded: 'done',
  failed: "couldn't write it",
  halted: 'stopped',
}

const name = (platform: AgentNetwork | null) => (platform ? NETWORK_NAMES[platform] ?? platform : 'Post')

interface Props {
  runId: string
  /** Opens a draft in place; without it, drafts link to Compose. */
  onOpenDraft?: (draftId: string) => void
  onReset?: () => void
  /** What to do with a writer's question; the brief form's wording by default. */
  detailHint?: string
}

/** Where an agent run is, and what it left: drafts, and questions only a person can answer. */
export function AgentRunProgress({
  runId,
  onOpenDraft,
  onReset,
  detailHint = 'Add it to the brief and try again.',
}: Props) {
  const { data: run, isError } = useAgentRun(runId)

  if (isError) return <p className="text-sm text-destructive">This run couldn't be loaded.</p>
  if (!run) return <p className="text-sm text-muted-foreground">Starting…</p>

  const output = (isFinished(run) ? run.output : {}) as Partial<AgentRunOutput>
  const steps = run.steps ?? []
  const asked = new Set((output.needs_detail ?? []).map((ask) => `${ask.author_id}-${ask.platform}`))

  return (
    <div className="space-y-3" aria-live="polite">
      {!isFinished(run) && (
        <p className="text-sm text-text-primary">
          {run.status === 'queued' ? 'Waiting to start…' : 'The agents are writing. This takes a minute or two.'}
        </p>
      )}

      {steps.length > 0 && (
        <ul className="space-y-1 text-sm">
          {steps.map((step) => (
            <li key={step.id} className="flex justify-between gap-3">
              <span>{name(step.platform)}</span>
              <span className="text-muted-foreground">
                {asked.has(`${step.author_id}-${step.platform}`) ? 'needs a detail' : STEP_WORDS[step.status]}
              </span>
            </li>
          ))}
        </ul>
      )}

      {run.status === 'failed' && <p className="text-sm text-destructive">{run.error || 'The run failed.'}</p>}
      {run.status === 'halted' && <p className="text-sm text-destructive">{run.error || 'Agents are stopped.'}</p>}

      {output.summary && <p className="text-sm text-muted-foreground">{output.summary}</p>}

      {(output.drafts ?? []).length > 0 && (
        <ul className="space-y-2">
          {output.drafts!.map((draft) => (
            <li key={draft.draft_id} className="flex items-center justify-between gap-3 rounded-lg border p-3 text-sm">
              <span>{name(draft.platform)} draft</span>
              {onOpenDraft ? (
                <Button size="sm" variant="outline" onClick={() => onOpenDraft(draft.draft_id)}>
                  Open in editor
                </Button>
              ) : (
                <Button size="sm" variant="outline" asChild>
                  <Link to={`/compose?draft=${draft.draft_id}`}>Open in Compose</Link>
                </Button>
              )}
            </li>
          ))}
        </ul>
      )}

      {(output.needs_detail ?? []).map((ask) => (
        <p key={`${ask.author_id}-${ask.platform}`} className="rounded-lg border border-dashed p-3 text-sm">
          <span className="font-medium">{name(ask.platform)} needs a detail:</span> {ask.question} {detailHint}
        </p>
      ))}

      {isFinished(run) && onReset && (
        <Button type="button" variant="ghost" size="sm" onClick={onReset}>
          Write something else
        </Button>
      )}
    </div>
  )
}
