import { useState } from 'react'
import { Link } from 'react-router-dom'
import {
  AlertCircle, AtSign, Check, CircleDashed, ExternalLink, Facebook, Heart, Instagram, Linkedin,
  Loader2, MessageSquare, Repeat2, Sparkles, Twitter, Cloud,
} from 'lucide-react'
import type { AmplificationActionRecord, AmplificationKind, AmplificationOption } from '@/api/amplification'
import {
  actionLabel, actionStatusText, canPress, commentLimit, isInFlight, latestAction, networkName, selfReported,
} from '@/lib/amplification'
import {
  useAmplificationAction, useSelfReportAmplification, useSuggestAmplificationComment,
} from '@/hooks/useAmplification'
import { usePostHog } from '@/hooks/usePostHog'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { Label } from '@/components/ui/label'
import {
  Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle,
} from '@/components/ui/dialog'
import { NetworkLogo } from '@/components/social/NetworkLogo'
import { cn } from '@/lib/utils'

export const NETWORK_ICONS: Record<string, React.ElementType> = {
  linkedin: Linkedin,
  twitter: Twitter,
  facebook: Facebook,
  instagram: Instagram,
  threads: AtSign,
  bluesky: Cloud,
  reddit: ({ className }: { className?: string }) => <NetworkLogo platform="reddit" mono className={className} />,
}

const KIND_ICONS: Record<AmplificationKind, React.ElementType> = {
  repost: Repeat2,
  like: Heart,
  comment: MessageSquare,
}

function StatusLine({ action }: { action: AmplificationActionRecord | undefined }) {
  const text = actionStatusText(action)
  if (!text || !action) return null
  const tone = action.status === 'verified'
    ? 'text-status-positive-text'
    : action.status === 'failed' || action.status === 'unconfirmed'
      ? 'text-destructive'
      : 'text-muted-foreground'
  const Icon = action.status === 'verified' ? Check : isInFlight(action) ? Loader2 : AlertCircle
  return (
    <p className={cn('flex items-start gap-1 text-xs', tone)} role="status">
      <Icon className={cn('mt-0.5 h-3 w-3 shrink-0', isInFlight(action) && 'animate-spin')} aria-hidden />
      <span>
        {actionLabel(action.kind as AmplificationKind, action.platform)}: {text}
      </span>
    </p>
  )
}

function CommentDialog({
  open, onOpenChange, workspaceId, postId, platform, initial, onSend, sending,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  workspaceId: string
  postId: string
  platform: string
  initial: string
  onSend: (body: string) => void
  sending: boolean
}) {
  const [body, setBody] = useState(initial)
  const suggest = useSuggestAmplificationComment(workspaceId)
  const limit = commentLimit(platform)
  const network = networkName(platform)

  const askForSuggestion = () => {
    suggest.mutate({ postId, platform }, { onSuccess: (text) => text && setBody(text.slice(0, limit)) })
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-[520px]">
        <DialogHeader>
          <DialogTitle>Comment on {network}</DialogTitle>
          <DialogDescription>
            This posts under your own {network} name. Nothing is sent until you press Send.
          </DialogDescription>
        </DialogHeader>
        <div className="space-y-2">
          <div className="flex items-center justify-between">
            <Label htmlFor="amp-comment">Your comment</Label>
            <Button type="button" variant="ghost" size="sm" onClick={askForSuggestion} disabled={suggest.isPending}>
              {suggest.isPending
                ? <Loader2 className="mr-1 h-3.5 w-3.5 animate-spin" />
                : <Sparkles className="mr-1 h-3.5 w-3.5" />}
              {body ? 'Suggest another' : 'Suggest a comment'}
            </Button>
          </div>
          <Textarea
            id="amp-comment"
            value={body}
            onChange={(e) => setBody(e.target.value.slice(0, limit))}
            rows={5}
            maxLength={limit}
            placeholder="Add something of your own: what you learned, who should read it."
          />
          <p className="text-right text-xs text-muted-foreground">{body.length}/{limit}</p>
        </div>
        <DialogFooter>
          <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>Cancel</Button>
          <Button type="button" disabled={!body.trim() || sending} onClick={() => onSend(body.trim())}>
            {sending ? 'Sending…' : `Send to ${network}`}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

function NetworkRow({
  option, postId, workspaceId, actions,
}: {
  option: AmplificationOption
  postId: string
  workspaceId: string
  actions: AmplificationActionRecord[]
}) {
  const { track } = usePostHog()
  const act = useAmplificationAction(workspaceId)
  const selfReport = useSelfReportAmplification(workspaceId)
  const [commentOpen, setCommentOpen] = useState(false)
  const Icon = NETWORK_ICONS[option.platform] ?? ExternalLink
  const network = networkName(option.platform)
  const reported = selfReported(actions, option.platform)
  const blockers = option.actions.filter((a) => !a.available && a.reason)
  const reasons = [...new Set(blockers.map((a) => a.reason as string))]
  const fixInSettings = blockers.some((a) => a.fix_in_settings)

  const send = (kind: AmplificationKind, body?: string) => {
    act.mutate({ postId, platform: option.platform, kind, body }, {
      onSuccess: () => {
        setCommentOpen(false)
        track('amplification_action_clicked', { platform: option.platform, kind })
      },
    })
  }

  return (
    <li className="space-y-2 rounded-md border p-3">
      <div className="flex items-center gap-2 text-sm">
        <Icon className="h-4 w-4 shrink-0" aria-hidden />
        <span className="font-medium">{network}</span>
        {option.account && (
          <span className="truncate text-xs text-muted-foreground">
            as {option.account.handle ? `@${option.account.handle}` : option.account.name}
          </span>
        )}
        {option.url && (
          <a
            href={option.url}
            target="_blank"
            rel="noopener noreferrer"
            className="ml-auto inline-flex items-center gap-1 text-xs text-primary underline"
          >
            Open post <ExternalLink className="h-3 w-3" aria-hidden />
          </a>
        )}
      </div>

      {option.actions.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {option.actions.map((a) => {
            const latest = latestAction(actions, option.platform, a.kind)
            const KindIcon = KIND_ICONS[a.kind]
            const done = latest?.status === 'verified'
            return (
              <Button
                key={a.kind}
                size="sm"
                variant={done ? 'secondary' : a.kind === 'repost' ? 'default' : 'outline'}
                disabled={!canPress(a, latest) || act.isPending}
                title={a.reason ?? undefined}
                onClick={() => (a.kind === 'comment' ? setCommentOpen(true) : send(a.kind))}
              >
                {done ? <Check className="mr-1 h-3.5 w-3.5" /> : <KindIcon className="mr-1 h-3.5 w-3.5" />}
                {actionLabel(a.kind, option.platform)}
              </Button>
            )
          })}
        </div>
      )}

      {option.actions.map((a) => (
        <StatusLine key={a.kind} action={latestAction(actions, option.platform, a.kind)} />
      ))}

      {reasons.length > 0 && (
        <p className="text-xs text-muted-foreground">
          {reasons.join(' ')}{' '}
          {fixInSettings && (
            <Link to="/settings?tab=integrations" className="text-primary underline">Open Settings</Link>
          )}
        </p>
      )}

      {option.actions.length === 0 && (
        <p className="text-xs text-muted-foreground">
          {option.platform === 'reddit'
            ? 'Open the post and comment only if you have something to add, in your own words. Reddit bans voting as a group, so please don’t vote as a favor. Record it here afterwards. '
            : `${network} lets Olli act only as a Page or business account, not as you. Share it there yourself, then record it here. `}
          Olli cannot check it, so it counts as self-reported.
        </p>
      )}

      <div className="flex items-center gap-2">
        {reported ? (
          <span className="inline-flex items-center gap-1 text-xs text-muted-foreground">
            <CircleDashed className="h-3 w-3" aria-hidden /> Self-reported
          </span>
        ) : (
          <Button
            size="sm"
            variant="ghost"
            className="h-7 px-2 text-xs text-muted-foreground"
            disabled={selfReport.isPending}
            onClick={() => selfReport.mutate({ postId, platform: option.platform }, {
              onSuccess: () => track('amplification_self_reported', { platform: option.platform }),
            })}
          >
            {option.platform === 'reddit' ? 'I joined in' : 'I shared it myself'}
          </Button>
        )}
      </div>

      {commentOpen && (
        <CommentDialog
          open={commentOpen}
          onOpenChange={setCommentOpen}
          workspaceId={workspaceId}
          postId={postId}
          platform={option.platform}
          initial=""
          onSend={(body) => send('comment', body)}
          sending={act.isPending}
        />
      )}
    </li>
  )
}

// One row per network the post went out on, with the buttons the signed-in
// member can use through their own connected account.
export function OneClickActions({
  postId, workspaceId, options, actions,
}: {
  postId: string
  workspaceId: string
  options: AmplificationOption[] | undefined
  actions: AmplificationActionRecord[] | undefined
}) {
  if (!options?.length) return null
  return (
    <ul className="space-y-2" aria-label="Amplify this post">
      {options.map((option) => (
        <NetworkRow
          key={`${option.platform}:${option.url ?? ''}`}
          option={option}
          postId={postId}
          workspaceId={workspaceId}
          actions={actions ?? []}
        />
      ))}
    </ul>
  )
}
