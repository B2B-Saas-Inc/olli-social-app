import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Calendar, Send } from 'lucide-react'
import toast from 'react-hot-toast'
import { socialAccountsApi } from '@/api/socialAccounts'
import { ImageAttachment, type AttachedImage } from '@/components/compose/ImageAttachment'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Checkbox } from '@/components/ui/checkbox'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { PLATFORM_NAMES, accountKind, fromLocalInput, postProblem, selectionProblem, toLocalInput } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'

interface Props {
  workspaceId: string
  content: string
  campaignId: string | null
  onPublished: (scheduled: boolean, platforms: string[]) => void
}

export function PublishPanel({ workspaceId, content, campaignId, onPublished }: Props) {
  const queryClient = useQueryClient()
  const [selected, setSelected] = useState<string[]>([])
  const [image, setImage] = useState<AttachedImage | null>(null)
  const [mode, setMode] = useState<'now' | 'later' | null>(null)
  const [scheduledAt, setScheduledAt] = useState('')

  const query = useQuery({
    queryKey: ['social-accounts', workspaceId],
    queryFn: () => socialAccountsApi.list(workspaceId),
    enabled: !!workspaceId,
  })
  const accounts = query.data?.accounts ?? []
  const needed = (query.data?.companyPagesNeeded ?? []).map((platform) => PLATFORM_NAMES[platform])
  const chosen = accounts.filter((a) => selected.includes(a.id))
  const problems = [selectionProblem(chosen), ...chosen.map((a) => postProblem(a, content, !!image))]
    .filter((problem): problem is string => problem !== null)
  const ready = chosen.length > 0 && problems.length === 0

  const publish = useMutation({
    mutationFn: () =>
      socialAccountsApi.createPost(workspaceId, {
        social_account_ids: chosen.map((a) => a.id),
        content,
        scheduled_for: mode === 'later' ? fromLocalInput(scheduledAt) : undefined,
        media_asset_id: image?.id,
        campaign_id: campaignId ?? undefined,
      }),
    onSuccess: () => {
      const scheduled = mode === 'later'
      const count = `${chosen.length} ${chosen.length === 1 ? 'account' : 'accounts'}`
      toast.success(scheduled ? `Scheduled for ${count}.` : `Publishing to ${count}. Check the calendar for the result.`)
      queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['drafts'] })
      onPublished(scheduled, chosen.map((a) => a.platform))
      setMode(null)
      setSelected([])
      setImage(null)
      setScheduledAt('')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The post was not accepted.')),
  })

  const toggle = (id: string, on: boolean) =>
    setSelected((current) => (on ? [...current, id] : current.filter((x) => x !== id)))

  return (
    <Card>
      <CardHeader className="pb-3">
        <CardTitle className="text-base">Publish to</CardTitle>
      </CardHeader>
      <CardContent className="space-y-4">
        {query.isLoading ? (
          <p className="text-sm text-muted-foreground">Loading accounts...</p>
        ) : query.isError ? (
          <div className="flex items-center gap-3">
            <p className="text-sm text-destructive">Your accounts did not load.</p>
            <Button variant="outline" size="sm" onClick={() => query.refetch()}>Retry</Button>
          </div>
        ) : accounts.length === 0 && needed.length === 0 ? (
          <p className="text-sm text-muted-foreground">
            No accounts connected yet.{' '}
            <Link to="/settings?tab=integrations" className="text-primary underline">Connect one in Settings.</Link>
          </p>
        ) : (
          <ul className="grid gap-2 sm:grid-cols-2">
            {accounts.map((account) => (
              <li key={account.id}>
                <label className="flex cursor-pointer items-start gap-3 rounded-md border p-3 hover:bg-accent">
                  <Checkbox
                    className="mt-0.5"
                    checked={selected.includes(account.id)}
                    onCheckedChange={(on) => toggle(account.id, on === true)}
                  />
                  <span className="min-w-0">
                    <span className="block truncate text-sm font-medium">{account.name}</span>
                    <span className="block text-xs text-muted-foreground">
                      {PLATFORM_NAMES[account.platform]} · {accountKind(account)}
                      {account.needs_reconnect && ' · Reconnect needed'}
                    </span>
                  </span>
                </label>
              </li>
            ))}
          </ul>
        )}

        {needed.length > 0 && (
          <p className="text-sm text-muted-foreground">
            No {needed.join(' or ')} company page is chosen for this workspace.{' '}
            <Link to="/settings?tab=integrations" className="text-primary underline">Choose one in Settings.</Link>
          </p>
        )}

        <ImageAttachment workspaceId={workspaceId} value={image} onChange={setImage} />

        {problems.length > 0 && content.trim() && (
          <ul className="space-y-1 text-sm text-destructive" role="alert">
            {problems.map((problem) => <li key={problem}>{problem}</li>)}
          </ul>
        )}

        <div className="flex flex-wrap items-center gap-2 border-t pt-3">
          <Button size="sm" onClick={() => setMode('now')} disabled={!ready}>
            <Send className="mr-1 h-3.5 w-3.5" /> Post now
          </Button>
          <Button size="sm" variant="outline" onClick={() => setMode('later')} disabled={!ready}>
            <Calendar className="mr-1 h-3.5 w-3.5" /> Schedule
          </Button>
          {chosen.length === 0 && accounts.length > 0 && (
            <span className="text-xs text-muted-foreground">Choose at least one account.</span>
          )}
        </div>
      </CardContent>

      <Dialog open={mode !== null} onOpenChange={(open) => !open && setMode(null)}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>{mode === 'later' ? 'Schedule post' : 'Post now'}</DialogTitle>
            <DialogDescription>
              {chosen.map((a) => `${a.name} (${PLATFORM_NAMES[a.platform]})`).join(', ')}
            </DialogDescription>
          </DialogHeader>
          {mode === 'later' && (
            <div className="space-y-1.5">
              <Label htmlFor="publish-at">Date and time</Label>
              <Input
                id="publish-at"
                type="datetime-local"
                value={scheduledAt}
                min={toLocalInput(new Date(Date.now() + 60_000))}
                onChange={(e) => setScheduledAt(e.target.value)}
              />
              <p className="text-xs text-muted-foreground">
                In your time zone, {Intl.DateTimeFormat().resolvedOptions().timeZone}.
              </p>
            </div>
          )}
          <DialogFooter>
            <Button variant="outline" onClick={() => setMode(null)}>Cancel</Button>
            <Button onClick={() => publish.mutate()} disabled={publish.isPending || (mode === 'later' && !scheduledAt)}>
              {publish.isPending ? 'Sending...' : mode === 'later' ? 'Schedule' : 'Publish'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </Card>
  )
}
