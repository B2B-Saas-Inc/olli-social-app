import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import toast from 'react-hot-toast'
import { Loader2 } from 'lucide-react'
import type { PlannedPost } from '@/api/weeklyPlan'
import { AccountBadge } from '@/components/social/NetworkLogo'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { useStartAgentRun } from '@/hooks/useAgentRuns'
import { cn } from '@/lib/utils'
import { networkName } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'
import { angleLabel, postStateLabel, postStateTone, weekRangeLabel, type PostTone } from '@/utils/weeklyPlan'

const ANSWER_LIMIT = 1000

const TONE_CLASSES: Record<PostTone, string> = {
  info: 'border-status-info-border bg-status-info-subtle text-status-info-text',
  warning: 'border-status-warning-border bg-status-warning-subtle text-status-warning-text',
  positive: 'border-status-positive-border bg-status-positive-subtle text-status-positive-text',
  negative: 'border-status-negative-border bg-status-negative-subtle text-status-negative-text',
  neutral: 'border-border bg-surface-muted text-text-secondary',
}

interface Props {
  post: PlannedPost
  /** The Monday of the plan's week. */
  weekOf: string
  /** The signed-in person, whose accounts the posts are for. */
  author: { name: string | null; photoUrl: string | null }
}

/** One post Olli planned: where it goes, what it is about, how far it has got and what the reader can do next. */
export function PlannedPostCard({ post, weekOf, author }: Props) {
  const navigate = useNavigate()
  const startRun = useStartAgentRun()
  const [answering, setAnswering] = useState(false)
  const [answer, setAnswer] = useState('')
  const [sent, setSent] = useState(false)

  const asking = post.state === 'needs_detail' && !!post.question && !sent
  const tone = sent ? 'info' : postStateTone(post.state)
  const label = sent ? 'Sent to the writer' : postStateLabel(post.state)
  const fieldId = `planned-answer-${post.platform}-${post.angle}-${post.goal.length}`

  // The plan keeps no link to a re-run, so the answer starts a new writer run for this one post;
  // its draft lands in Approvals like the rest.
  const submit = () => {
    const detail = answer.trim()
    if (!detail) return
    startRun.mutate(
      {
        goal: post.goal,
        platforms: [post.platform],
        angle: post.angle,
        sources: [{ text: detail }],
        ...(post.campaign_id ? { campaign_id: post.campaign_id } : {}),
      },
      {
        onSuccess: () => {
          setSent(true)
          setAnswering(false)
          toast.success('Sent. The draft will appear in Approvals.')
        },
        onError: (error) => toast.error(apiErrorMessage(error, 'Olli could not send your answer.')),
      },
    )
  }

  return (
    <li className="flex min-w-0 flex-col gap-3 rounded-lg border border-border bg-surface-raised p-4">
      <div className="flex items-start justify-between gap-3">
        <div className="flex min-w-0 items-center gap-3">
          <AccountBadge platform={post.platform} name={author.name} avatarUrl={author.photoUrl} size="md" />
          <div className="min-w-0">
            <p className="truncate text-sm font-medium text-text-primary">{networkName(post.platform)}</p>
            <p className="text-xs text-text-tertiary">
              {weekRangeLabel(weekOf)} · {angleLabel(post.angle)}
            </p>
          </div>
        </div>
        <Badge variant="outline" className={cn('shrink-0 gap-1.5 whitespace-nowrap', TONE_CLASSES[tone])}>
          {post.state === 'writing' && !sent && <Loader2 className="h-3 w-3 animate-spin motion-reduce:animate-none" aria-hidden />}
          {label}
        </Badge>
      </div>

      <div className="space-y-1">
        <p className="text-sm text-text-primary">{post.goal}</p>
        {post.reason && <p className="text-xs text-text-tertiary">{post.reason}</p>}
      </div>

      {asking && (
        <div className="space-y-2 rounded-md border border-status-warning-border bg-status-warning-subtle p-3">
          <p className="text-sm text-text-primary">
            <span className="font-medium">The writer asked: </span>
            {post.question}
          </p>
          {answering ? (
            <div className="space-y-2">
              <Label htmlFor={fieldId} className="sr-only">Your answer</Label>
              <Textarea
                id={fieldId}
                value={answer}
                rows={3}
                maxLength={ANSWER_LIMIT}
                autoFocus
                placeholder="Add the detail the writer needs"
                onChange={(e) => setAnswer(e.target.value)}
              />
              <div className="flex gap-2">
                <Button size="sm" onClick={submit} disabled={startRun.isPending || answer.trim() === ''}>
                  {startRun.isPending ? 'Sending…' : 'Send answer'}
                </Button>
                <Button size="sm" variant="ghost" onClick={() => setAnswering(false)} disabled={startRun.isPending}>
                  Cancel
                </Button>
              </div>
            </div>
          ) : (
            <Button size="sm" variant="outline" onClick={() => setAnswering(true)}>Answer the writer</Button>
          )}
        </div>
      )}

      {sent && (
        <p className="text-xs text-text-secondary">The writer has your answer. This post will be in Approvals shortly.</p>
      )}

      {post.state === 'waiting' && (
        <div>
          <Button size="sm" variant="outline" onClick={() => navigate('/approvals')}>Review in Approvals</Button>
        </div>
      )}
      {post.state === 'drafted' && (
        <div>
          <Button size="sm" variant="outline" onClick={() => navigate('/drafts')}>Open in Drafts</Button>
        </div>
      )}
    </li>
  )
}
