import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import { useAuthStore } from '@/stores/authStore'
import { draftsApi } from '@/api/drafts'
import { socialAccountsApi } from '@/api/socialAccounts'
import { PageHeader } from '@/components/shared/PageHeader'
import { AccountBadge } from '@/components/social/NetworkLogo'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { networkName } from '@/lib/social'
import { formatDate } from '@/lib/utils'
import { displayText } from '@/lib/mentions'
import { apiErrorMessage } from '@/utils/apiError'
import { liveSuggestion, suggestionLine } from '@/utils/scheduleSuggestion'
import { approvalByline, approvalKind, approvalTime, postingAccounts, type ApprovalKind, type TimeChoice } from '@/utils/approvals'
import type { Draft, SocialAccount } from '@/types'

const NOTE_LIMIT = 1000

const authorName = (draft: Draft) => draft.user?.display_name || draft.user?.full_name || draft.user?.email || null

const draftText = (draft: Draft) =>
  displayText(draft.content || Object.values(draft.variants ?? {}).find((v) => v?.content)?.content || '')

function stateSentence(mine: number, others: number): string {
  if (mine === 0 && others === 0) return 'Nothing is waiting for you.'
  const yours = mine === 1 ? 'One post waits for your approval.' : `${mine} posts wait for your approval.`
  if (others === 0) return yours
  const team = others === 1 ? 'one more waits for someone else' : `${others} more wait for someone else`
  return mine === 0 ? `Nothing waits for you; ${team}.` : `${yours.slice(0, -1)}; ${team}.`
}

/**
 * Approvals: the posts waiting for a person before they are scheduled. Olli's agents write a
 * post for its author, who approves it here; approving schedules it on their account at the time
 * they choose. A held automation's post waits for an admin. Nothing here is published unapproved.
 */
export default function ApprovalsPage() {
  const { workspaceId } = useWorkspace()
  const { isAdmin } = useRole()
  const userId = useAuthStore((s) => s.user?.id)

  const query = useQuery({
    queryKey: ['approvals', workspaceId],
    queryFn: () => draftsApi.listWaiting(workspaceId, { per_page: 50 }),
    enabled: !!workspaceId,
  })
  const accountsQuery = useQuery({
    queryKey: ['social-accounts', workspaceId],
    queryFn: () => socialAccountsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const drafts = query.data?.drafts ?? []
  const withKind = drafts.map((draft) => ({ draft, kind: approvalKind(draft, userId) }))
  const mine = withKind.filter((item) => item.kind === 'mine' || (item.kind === 'automation' && isAdmin))
  const others = withKind.filter((item) => !mine.includes(item))

  return (
    <div className="max-w-[760px]">
      <PageHeader
        title="Approvals"
        description={query.isLoading ? 'Posts waiting for your approval.' : stateSentence(mine.length, others.length)}
      />

      {query.isLoading ? (
        <p className="text-text-tertiary">Loading…</p>
      ) : query.isError ? (
        <p className="text-text-secondary">{apiErrorMessage(query.error, 'Approvals could not be loaded.')}</p>
      ) : drafts.length === 0 ? (
        <p className="max-w-[560px] text-text-secondary">
          When Olli's agents write a post for you, it waits here. Nothing is scheduled or published until you approve it.
        </p>
      ) : (
        <div className="space-y-10">
          {mine.length > 0 && (
            <section aria-labelledby="approvals-yours" className="space-y-4">
              <h2 id="approvals-yours" className="sr-only">Waiting for you</h2>
              {mine.map(({ draft, kind }) => (
                <ApprovalCard key={draft.id} draft={draft} kind={kind} accounts={accountsQuery.data?.accounts ?? []} isAdmin={isAdmin} />
              ))}
            </section>
          )}
          {others.length > 0 && (
            <section aria-labelledby="approvals-team" className="space-y-4">
              <h2 id="approvals-team" className="text-base font-semibold text-text-primary">Waiting for someone else</h2>
              <p className="-mt-2 text-sm text-text-secondary">
                Each of these goes out under its author's name, so only they can approve it. You can turn one down.
              </p>
              {others.map(({ draft, kind }) => (
                <ApprovalCard key={draft.id} draft={draft} kind={kind} accounts={[]} isAdmin={isAdmin} />
              ))}
            </section>
          )}
        </div>
      )}
    </div>
  )
}

function ApprovalCard({ draft, kind, accounts, isAdmin }: {
  draft: Draft
  kind: ApprovalKind
  accounts: SocialAccount[]
  isAdmin: boolean
}) {
  const { workspaceId } = useWorkspace()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const suggestion = liveSuggestion(draft.schedule_suggestion)
  const options = kind === 'mine' ? postingAccounts(accounts, draft.platform) : []
  const [choice, setChoice] = useState<TimeChoice>(suggestion ? 'suggested' : 'next_open_slot')
  const [picked, setPicked] = useState('')
  const [accountId, setAccountId] = useState<string | undefined>(undefined)
  const [rejecting, setRejecting] = useState(false)
  const [note, setNote] = useState('')

  const text = draftText(draft)
  const name = authorName(draft)
  const at = approvalTime(choice, picked)
  const canApprove = kind === 'mine' || (kind === 'automation' && isAdmin)
  const missingAccount = kind === 'mine' && accounts.length > 0 && options.length === 0

  const refresh = () => {
    for (const key of ['approvals', 'drafts', 'nav-counts', 'calendar_events']) {
      queryClient.invalidateQueries({ queryKey: [key, workspaceId] })
    }
  }

  const approve = useMutation({
    mutationFn: () => draftsApi.approve(workspaceId, draft.id, kind === 'mine'
      ? { at: at ?? undefined, social_account_id: accountId ?? options[0]?.id }
      : {}),
    onSuccess: ({ scheduledFor, warnings }) => {
      refresh()
      const when = scheduledFor ? `Scheduled for ${formatDate(scheduledFor, 'EEE, MMM d, h:mm a')}.` : 'Approved.'
      toast.success(warnings[0] ? `${when} ${warnings[0].message}` : when)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'That did not work. Try again.')),
  })

  const reject = useMutation({
    mutationFn: () => draftsApi.reject(workspaceId, draft.id, note.trim()),
    onSuccess: () => {
      refresh()
      setRejecting(false)
      toast.success(kind === 'mine' ? 'Turned down. It stays in Drafts if you want to rework it.' : 'Turned down. It stays in their Drafts.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'That did not work. Try again.')),
  })

  const label = text ? text.slice(0, 60) : 'this post'

  return (
    <Card className="p-5">
      <div className="flex items-center gap-3">
        <Avatar className="h-8 w-8">
          {draft.user?.photo_url && <AvatarImage src={draft.user.photo_url} alt="" />}
          <AvatarFallback>{(name || '?').slice(0, 1).toUpperCase()}</AvatarFallback>
        </Avatar>
        <p className="min-w-0 flex-1 text-sm text-text-secondary">
          <span className="font-medium text-text-primary">{networkName(draft.platform)}</span>{' '}
          {approvalByline(kind, name)}
          {kind !== 'automation' && <span className="text-text-tertiary"> · written by Olli's agents</span>}
        </p>
        <span className="shrink-0 text-sm text-text-tertiary">{formatDate(draft.created_at, 'MMM d')}</span>
      </div>

      <p className="mt-4 max-w-[65ch] whitespace-pre-wrap break-words text-text-primary">
        {text || <span className="text-text-tertiary">No text yet</span>}
      </p>

      {suggestion && (
        <p className="mt-4 text-sm text-text-secondary">
          <span className="text-text-primary">{suggestionLine(suggestion)}</span> {suggestion.reason}
        </p>
      )}

      {canApprove && kind === 'mine' && !missingAccount && (
        <div className="mt-5 flex flex-wrap items-end gap-3">
          <div className="space-y-1.5">
            <Label htmlFor={`when-${draft.id}`} className="text-sm text-text-secondary">When</Label>
            <Select value={choice} onValueChange={(value) => setChoice(value as TimeChoice)}>
              <SelectTrigger id={`when-${draft.id}`} className="w-[200px]"><SelectValue /></SelectTrigger>
              <SelectContent>
                {suggestion && <SelectItem value="suggested">Olli's suggested time</SelectItem>}
                <SelectItem value="next_open_slot">Next open slot</SelectItem>
                <SelectItem value="pick">Pick a time</SelectItem>
              </SelectContent>
            </Select>
          </div>
          {choice === 'pick' && (
            <div className="space-y-1.5">
              <Label htmlFor={`time-${draft.id}`} className="text-sm text-text-secondary">Time</Label>
              <Input id={`time-${draft.id}`} type="datetime-local" value={picked} onChange={(e) => setPicked(e.target.value)} className="w-[220px]" />
            </div>
          )}
          {options.length > 1 && (
            <div className="space-y-1.5">
              <Label htmlFor={`account-${draft.id}`} className="text-sm text-text-secondary">Post from</Label>
              <Select value={accountId ?? options[0]?.id} onValueChange={setAccountId}>
                <SelectTrigger id={`account-${draft.id}`} className="w-[220px]"><SelectValue /></SelectTrigger>
                <SelectContent>
                  {options.map((account) => (
                    <SelectItem key={account.id} value={account.id}>
                      <span className="flex items-center gap-2"><AccountBadge platform={null} name={account.name} avatarUrl={account.avatar_url} size="xs" />{account.name}</span>
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
          )}
        </div>
      )}

      {missingAccount && (
        <p className="mt-4 text-sm text-text-secondary">
          Connect your {networkName(draft.platform)} account in Settings to schedule this post.
        </p>
      )}
      {kind === 'automation' && !isAdmin && <p className="mt-4 text-sm text-text-secondary">Waiting for an admin's approval.</p>}
      {kind === 'teammate' && <p className="mt-4 text-sm text-text-secondary">Waiting for {name || 'its author'} to approve it.</p>}

      <div className="mt-5 flex flex-wrap items-center gap-2">
        {canApprove && (
          <Button
            onClick={() => approve.mutate()}
            disabled={approve.isPending || missingAccount || (kind === 'mine' && at === null)}
            aria-label={`Approve and schedule: ${label}`}
          >
            {approve.isPending ? 'Scheduling…' : 'Approve and schedule'}
          </Button>
        )}
        {(kind === 'mine' || (kind === 'automation' && isAdmin)) && (
          <Button variant="outline" onClick={() => navigate(`/compose?draft=${draft.id}`)} aria-label={`Edit: ${label}`}>Edit</Button>
        )}
        {(canApprove || isAdmin) && (
          <Button variant="ghost" onClick={() => setRejecting(true)} aria-label={`Turn down: ${label}`}>Turn down</Button>
        )}
      </div>

      <Dialog open={rejecting} onOpenChange={setRejecting}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Turn this post down?</DialogTitle>
            <DialogDescription>
              Nothing is scheduled. {kind === 'mine' ? 'It stays in your Drafts.' : `It stays in ${name || 'its author'}'s Drafts.`}
            </DialogDescription>
          </DialogHeader>
          <div className="space-y-1.5">
            <Label htmlFor={`note-${draft.id}`}>Note, if you want to say why</Label>
            <Textarea id={`note-${draft.id}`} value={note} maxLength={NOTE_LIMIT} rows={3} onChange={(e) => setNote(e.target.value)} />
            <p className="text-sm text-text-tertiary">Saved on the draft{kind === 'teammate' && name ? `, where ${name} sees it` : ''}.</p>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setRejecting(false)} disabled={reject.isPending}>Keep it</Button>
            <Button variant="destructive" onClick={() => reject.mutate()} disabled={reject.isPending}>
              {reject.isPending ? 'Turning down…' : 'Turn down'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </Card>
  )
}
