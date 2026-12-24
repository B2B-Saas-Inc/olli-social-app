import { useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { PlusIcon } from '@olli-social/icons/react'
import { commentCampaignsApi, type CommentCampaign } from '@/api/commentCampaigns'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Button } from '@/components/ui/button'
import { Switch } from '@/components/ui/switch'
import { useRole } from '@/hooks/useRole'
import { useWorkspace } from '@/hooks/useWorkspace'
import { cn } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { countsLine, type CampaignInput } from '@/utils/commentCampaigns'
import { CampaignForm } from './CampaignForm'
import { CampaignPeople } from './CampaignPeople'

const NEW = 'new'

export default function CommentCampaignsPage() {
  const { workspaceId } = useWorkspace()
  const { isAdmin } = useRole()
  const queryClient = useQueryClient()
  const [params, setParams] = useSearchParams()
  const [deleting, setDeleting] = useState<CommentCampaign | null>(null)
  const [announcement, setAnnouncement] = useState('')

  const queryKey = ['comment-campaigns', workspaceId]
  const list = useQuery({ queryKey, queryFn: () => commentCampaignsApi.list(workspaceId), enabled: !!workspaceId })
  const campaigns = list.data ?? []
  const param = params.get('campaign')
  const creating = isAdmin && (param === NEW || (list.isSuccess && campaigns.length === 0))
  const selected = creating ? null : campaigns.find((c) => c.id === param) ?? campaigns[0] ?? null
  const select = (id: string) => setParams({ campaign: id }, { replace: true })

  const refresh = () => queryClient.invalidateQueries({ queryKey })
  const onError = (error: unknown) => toast.error(apiErrorMessage(error, 'That did not work. Try again.'))

  const save = useMutation({
    mutationFn: (input: CampaignInput) => commentCampaignsApi.save(workspaceId, selected?.id ?? null, input),
    onSuccess: async (campaign) => {
      const turnedOff = selected?.enabled && !campaign.enabled
      setAnnouncement(turnedOff ? 'Saved and turned off.' : 'Saved.')
      toast.success(turnedOff ? 'Saved. The campaign is now off; turn it on again when it is ready.' : 'Saved.')
      await refresh()
      select(campaign.id)
    },
    onError,
  })
  const toggle = useMutation({
    mutationFn: ({ id, on }: { id: string; on: boolean }) => commentCampaignsApi.setEnabled(workspaceId, id, on),
    onSuccess: (campaign) => {
      setAnnouncement(`${campaign.name} is ${campaign.enabled ? 'on' : 'off'}.`)
      refresh()
    },
    onError,
  })
  const remove = useMutation({
    mutationFn: (id: string) => commentCampaignsApi.remove(workspaceId, id),
    onSuccess: () => {
      setDeleting(null)
      setAnnouncement('Deleted.')
      setParams({}, { replace: true })
      refresh()
    },
    onError,
  })

  return (
    <div className="space-y-8">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-3xl font-semibold text-text-primary">Comment to DM</h1>
          <p className="mt-1 text-text-secondary">Someone comments your keyword, and Olli sends them the link in a private message.</p>
        </div>
        {isAdmin && campaigns.length > 0 && (
          <Button variant="outline" onClick={() => select(NEW)} aria-pressed={creating}>
            <PlusIcon size={16} aria-hidden /> New campaign
          </Button>
        )}
      </header>
      <p role="status" aria-live="polite" className="sr-only">{announcement}</p>

      {campaigns.length > 0 && (
        <ul aria-label="Campaigns" className="border-y border-border-default">
          {campaigns.map((c) => {
            const current = selected?.id === c.id
            const blocked = !c.enabled && c.problems.length > 0
            return (
              <li key={c.id} className={cn('flex flex-wrap items-center gap-4 border-b border-border-default px-3 py-4 last:border-b-0',
                current && 'bg-fill-brand-subtle shadow-[inset_2px_0_0_var(--olli-color-fill-brand)]')}>
                <button type="button" onClick={() => select(c.id)} aria-current={current || undefined}
                  className="min-w-[min(100%,16rem)] flex-1 text-start focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus-ring">
                  <span className="block font-semibold text-text-primary">{c.name}</span>
                  <span className="mt-0.5 block text-sm text-text-secondary">
                    {[c.keywords.join(', '), c.account_name].filter(Boolean).join(' on ')}
                  </span>
                  {c.problems.length > 0 && <span className="mt-0.5 block text-sm text-text-secondary">Not ready: {c.problems[0]}</span>}
                </button>
                <span className="text-sm text-text-secondary">{countsLine(c.counts)}</span>
                <label className="flex items-center gap-2 text-sm text-text-primary">
                  <Switch checked={c.enabled} aria-label={`${c.name}: ${c.enabled ? 'on' : 'off'}`}
                    disabled={!isAdmin || toggle.isPending || blocked} title={blocked ? c.problems[0] : undefined}
                    onCheckedChange={(on) => toggle.mutate({ id: c.id, on })} />
                  <span className="w-7">{c.enabled ? 'On' : 'Off'}</span>
                </label>
              </li>
            )
          })}
        </ul>
      )}

      {list.isLoading && <p className="text-text-secondary">Loading campaigns…</p>}
      {list.isError && (
        <p role="alert" className="text-text-secondary">
          Could not load campaigns. <Button variant="link" className="h-auto p-0" onClick={() => list.refetch()}>Try again</Button>
        </p>
      )}
      {list.isSuccess && !creating && !selected && (
        <p className="rounded-lg border border-dashed border-border-default p-8 text-center text-text-secondary">
          No campaigns yet. An admin can set one up.
        </p>
      )}
      {(creating || selected) && (
        <CampaignForm key={selected?.id ?? NEW} workspaceId={workspaceId} campaign={selected} isAdmin={isAdmin} saving={save.isPending}
          onSave={(input) => save.mutate(input)} onDelete={() => setDeleting(selected)} />
      )}
      {selected && <CampaignPeople key={`people-${selected.id}`} workspaceId={workspaceId} campaign={selected} />}

      <ConfirmDialog open={!!deleting} onOpenChange={() => setDeleting(null)} title="Delete this campaign?"
        description="The list of people it messaged goes with it. Anyone still waiting will not get the link."
        confirmLabel="Delete" onConfirm={() => deleting && remove.mutate(deleting.id)} loading={remove.isPending} />
    </div>
  )
}
