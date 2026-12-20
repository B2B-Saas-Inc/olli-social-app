import { Link } from 'react-router-dom'
import {
  AlertCircle, AtSign, CheckCircle2, CircleDashed, Cloud, Facebook, HelpCircle, Instagram, Linkedin, Loader2,
  PenLine, Twitter,
} from 'lucide-react'
import { Button } from '@/components/ui/button'
import { useAgentRun } from '@/hooks/useAgentRuns'
import { NETWORK_NAMES, isFinished, type AgentBrief, type AgentNetwork, type AgentRunOutput } from '@/api/agentRuns'
import {
  agentRunCards, agentRunHeadline, agentRunImageNote, briefForRerun, plainSummary, type RunCard, type RunCardState,
} from '@/utils/agentRunCards'
import { cn } from '@/lib/utils'

const ICONS: Record<string, React.ElementType> = {
  linkedin: Linkedin, twitter: Twitter, facebook: Facebook, instagram: Instagram, threads: AtSign, bluesky: Cloud,
}

const STATES: Record<RunCardState, { label: string; icon: React.ElementType; className: string }> = {
  waiting: { label: 'Waiting', icon: CircleDashed, className: 'text-text-secondary' },
  writing: { label: 'Writing', icon: Loader2, className: 'text-text-primary' },
  ready: { label: 'Draft ready', icon: CheckCircle2, className: 'text-status-positive-text' },
  question: { label: 'Needs a detail', icon: HelpCircle, className: 'text-status-warning-text' },
  failed: { label: "Couldn't write it", icon: AlertCircle, className: 'text-status-negative-text' },
  stopped: { label: 'Stopped', icon: AlertCircle, className: 'text-status-negative-text' },
}

const networkName = (platform: string) => NETWORK_NAMES[platform as AgentNetwork] ?? platform

interface Props {
  runId: string
  /** Opens a draft in place; without it, drafts link to Compose. */
  onOpenDraft?: (draftId: string) => void
  /** Opens every ready draft in place as one post; without it, they link to Compose together. */
  onOpenAll?: (draftIds: string[]) => void
  onReset?: () => void
  /** Reopens the brief form with this run's brief, to change it and run again. */
  onEditBrief?: (brief: AgentBrief) => void
  /** What to do with a writer's question; the brief form's wording by default. */
  detailHint?: string
}

/** Where an agent run is, one card per post: the draft, a question only a person can answer, or why it failed. */
export function AgentRunProgress({
  runId,
  onOpenDraft,
  onOpenAll,
  onReset,
  onEditBrief,
  detailHint = 'Add it to the brief and run it again.',
}: Props) {
  const { data: run, isError } = useAgentRun(runId)

  if (isError) return <p className="text-sm text-status-negative-text">This run couldn't be loaded.</p>
  if (!run) return <p className="text-sm text-text-secondary">Starting…</p>

  const done = isFinished(run)
  const cards = agentRunCards(run)
  const authors = new Set(cards.map((card) => card.authorId))
  const note = done ? plainSummary((run.output as Partial<AgentRunOutput>).summary) : ''
  const imageNote = agentRunImageNote(run)
  const imageAsked = !!run.input.image
  const stuck = cards.some((card) => card.state === 'question' || card.state === 'failed')
  const ready = cards.filter((card) => card.state === 'ready' && card.draftId && card.text !== null).map((card) => card.draftId!)

  return (
    <div className="space-y-4" aria-live="polite">
      <div className="space-y-1">
        <p className="flex items-center gap-2 text-sm font-medium text-text-primary">
          {!done && <Loader2 className="h-4 w-4 animate-spin text-text-secondary" aria-hidden />}
          {agentRunHeadline(run.status, cards)}
        </p>
        <p className="text-xs text-text-secondary">
          {done
            ? 'Drafts are saved for you to review. Nothing is posted until someone schedules it.'
            : imageAsked
              ? 'This takes a few minutes: the image is made once the posts are written. You can leave this page: the run keeps going and stays under Past runs.'
              : 'This takes a minute or two. You can leave this page: the run keeps going and stays under Past runs.'}
        </p>
      </div>

      {imageNote && (
        <p className="flex items-start gap-2 rounded-md border border-border-subtle bg-surface-raised p-3 text-sm text-text-primary">
          <AlertCircle className="mt-0.5 h-4 w-4 shrink-0 text-status-warning-text" aria-hidden />
          {imageNote}
        </p>
      )}

      {done && ready.length > 1 && (
        onOpenAll ? (
          <Button type="button" size="sm" onClick={() => onOpenAll(ready)}>Open all {ready.length} in the editor</Button>
        ) : (
          <Button size="sm" asChild>
            <Link to={`/compose?drafts=${ready.join(',')}`}>Open all {ready.length} in Compose</Link>
          </Button>
        )
      )}

      <ul className="space-y-3">
        {cards.map((card) => (
          <PostCard
            key={card.key}
            card={card}
            showAuthor={authors.size > 1}
            detailHint={detailHint}
            onOpenDraft={onOpenDraft}
          />
        ))}
      </ul>

      {note && (
        <details className="text-sm text-text-secondary">
          <summary className="cursor-pointer select-none text-xs font-medium">What the agents said</summary>
          <p className="mt-2 whitespace-pre-line">{note}</p>
        </details>
      )}

      {done && (onReset || onEditBrief) && (
        <div className="flex flex-wrap items-center gap-2 border-t border-border-subtle pt-3">
          {onEditBrief && (
            <Button type="button" variant={stuck ? 'default' : 'outline'} size="sm" onClick={() => onEditBrief(briefForRerun(run.input, cards))}>
              <PenLine className="mr-1.5 h-3.5 w-3.5" aria-hidden /> Edit the brief and run again
            </Button>
          )}
          {onReset && (
            <Button type="button" variant="ghost" size="sm" onClick={onReset}>
              Write something else
            </Button>
          )}
        </div>
      )}
    </div>
  )
}

function PostCard({ card, showAuthor, detailHint, onOpenDraft }: {
  card: RunCard
  showAuthor: boolean
  detailHint: string
  onOpenDraft?: (draftId: string) => void
}) {
  const Icon = ICONS[card.platform] ?? PenLine
  const state = STATES[card.state]
  const StateIcon = state.icon

  return (
    <li className="rounded-lg border border-border-subtle bg-surface-raised p-4">
      <div className="flex items-center gap-2 text-sm">
        <Icon className="h-4 w-4 shrink-0 text-text-secondary" aria-hidden />
        <span className="font-medium text-text-primary">{networkName(card.platform)}</span>
        {showAuthor && card.authorName && <span className="truncate text-text-secondary">as {card.authorName}</span>}
        <span className={cn('ml-auto flex shrink-0 items-center gap-1.5 text-xs font-medium', state.className)}>
          <StateIcon className={cn('h-3.5 w-3.5', card.state === 'writing' && 'animate-spin')} aria-hidden />
          {state.label}
        </span>
      </div>

      {card.state === 'ready' && (
        <div className="mt-3 space-y-3">
          {card.text === null ? (
            <p className="text-sm text-text-secondary">This draft has been deleted since.</p>
          ) : (
            <div className="flex items-start gap-3">
              {card.image?.url && (
                <img
                  src={card.image.url}
                  alt={card.image.alt}
                  loading="lazy"
                  className="h-20 w-20 shrink-0 rounded-md border border-border-subtle bg-muted object-cover"
                />
              )}
              <p className="line-clamp-5 min-w-0 whitespace-pre-line text-sm text-text-primary">{card.text}</p>
            </div>
          )}
          {card.platform === 'instagram' && card.text !== null && !card.image && (
            <p className="text-xs text-text-secondary">Add a photo or video in the editor before it can be scheduled.</p>
          )}
          {card.draftId && card.text !== null && (
            onOpenDraft ? (
              <Button size="sm" variant="outline" onClick={() => onOpenDraft(card.draftId!)}>Open in editor</Button>
            ) : (
              <Button size="sm" variant="outline" asChild>
                <Link to={`/compose?drafts=${card.draftId}`}>Open in Compose</Link>
              </Button>
            )
          )}
        </div>
      )}

      {card.state === 'question' && (
        <p className="mt-3 text-sm text-text-primary">
          {card.question} <span className="text-text-secondary">{detailHint}</span>
        </p>
      )}

      {(card.state === 'failed' || card.state === 'stopped') && (
        <p className="mt-3 text-sm text-text-primary">
          {card.reason}
          {card.attempts > 1 && <span className="text-text-secondary"> The agents tried {card.attempts} times.</span>}
        </p>
      )}

      {card.state === 'writing' && card.note && <p className="mt-2 text-xs text-text-secondary">{card.note}</p>}
    </li>
  )
}
