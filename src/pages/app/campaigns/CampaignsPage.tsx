import { apiValidationMessage } from '@/utils/apiError'
import { useState } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { EllipsisIcon, PlusIcon } from '@olli-social/icons/react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePostHog } from '@/hooks/usePostHog'
import { campaignsApi } from '@/api/campaigns'
import { PageHeader } from '@/components/shared/PageHeader'
import { SearchInput } from '@/components/shared/SearchInput'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Pagination } from '@/components/shared/Pagination'
import { Button } from '@/components/ui/button'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle,
} from '@/components/ui/dialog'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { formatDate } from '@/lib/utils'
import { networkName } from '@/lib/social'
import { campaignsSentence, counted } from '@/utils/tabSentences'
import { usePagination } from '@/hooks/usePagination'
import { useDebounce } from '@/hooks/useDebounce'
import { CampaignForm } from './CampaignForm'
import type { Campaign, CreateCampaignInput } from '@/types'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

const PURPOSE_LABEL: Record<string, string> = {
  awareness: 'Awareness',
  engagement: 'Engagement',
  conversion: 'Conversion',
  nurture: 'Nurture',
}

const STATUS: Record<Campaign['status'], { label: string; dot: string; text: string }> = {
  active: { label: 'Active', dot: 'bg-status-positive-fill', text: 'text-status-positive-text' },
  draft: { label: 'Draft', dot: 'bg-text-tertiary', text: 'text-text-secondary' },
  completed: { label: 'Completed', dot: 'bg-text-tertiary', text: 'text-text-secondary' },
  archived: { label: 'Archived', dot: 'bg-border-default', text: 'text-text-tertiary' },
}

export default function CampaignsPage() {
  const { workspaceId } = useWorkspace()
  const { track } = usePostHog()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [search, setSearch] = useState('')
  const debouncedSearch = useDebounce(search, 300)
  const { page, goToPage, paginationParams } = usePagination()
  // "Add a second campaign" on Goals and the Dashboard opens the form (?new=1).
  const [searchParams, setSearchParams] = useSearchParams()
  const [createOpen, setCreateOpenState] = useState(() => searchParams.get('new') === '1')
  const setCreateOpen = (open: boolean) => {
    setCreateOpenState(open)
    if (!open && searchParams.has('new')) setSearchParams((p) => { p.delete('new'); return p }, { replace: true })
  }
  const [deleteId, setDeleteId] = useState<string | null>(null)

  const campaignsQuery = useQuery({
    queryKey: ['campaigns', workspaceId, debouncedSearch, page],
    queryFn: () =>
      campaignsApi.list(workspaceId, {
        ...paginationParams,
        search: debouncedSearch || undefined,
      }),
    enabled: !!workspaceId,
  })

  const createMutation = useMutation({
    mutationFn: (data: CreateCampaignInput) => campaignsApi.create(workspaceId, data),
    onSuccess: (campaign) => {
      queryClient.invalidateQueries({ queryKey: ['campaigns', workspaceId] })
      toast.success('Campaign created')
      setCreateOpen(false)
      track('campaign_created', { campaign_id: campaign.id, title: campaign.title })
    },
    onError: (error) => toast.error(apiValidationMessage(error, 'Failed to create campaign')),
  })

  const deleteMutation = useMutation({
    mutationFn: (campaignId: string) => campaignsApi.destroy(workspaceId, campaignId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['campaigns', workspaceId] })
      toast.success('Campaign deleted')
      setDeleteId(null)
    },
    onError: () => toast.error('Failed to delete campaign'),
  })

  const campaigns = campaignsQuery.data?.campaigns || []
  const meta = campaignsQuery.data?.meta
  const sentence = campaignsQuery.isLoading || !meta
    ? 'Your content campaigns.'
    : debouncedSearch
      ? `${counted(meta.total_count, 'campaign').replace(/^./, (c) => c.toUpperCase())} ${meta.total_count === 1 ? 'matches' : 'match'} "${debouncedSearch}".`
      : campaignsSentence(meta.total_count, meta.active_count ?? campaigns.filter((c) => c.status === 'active').length)

  return (
    <div className="space-y-6">
      <PageHeader
        title="Campaigns"
        description={sentence}
        action={
          <RequireAdmin>
            <Button onClick={() => setCreateOpen(true)}>
              <PlusIcon className="mr-2 h-4 w-4" aria-hidden />
              New campaign
            </Button>
          </RequireAdmin>
        }
      />

      <SearchInput
        onSearch={setSearch}
        placeholder="Search campaigns"
        className="max-w-sm"
      />

      {campaignsQuery.isLoading ? (
        <p className="text-text-tertiary">Loading campaigns…</p>
      ) : campaigns.length === 0 ? (
        <p className="text-text-secondary">
          {debouncedSearch ? 'No campaign title matches that search.' : 'No campaigns yet. A campaign gives the team a brief, prompts and the networks to post on.'}
        </p>
      ) : (
        <>
          <ul className="border-t border-border-default" aria-label="Campaigns">
            {campaigns.map((campaign) => (
              <CampaignRow key={campaign.id} campaign={campaign} onDelete={() => setDeleteId(campaign.id)} />
            ))}
          </ul>
          {meta && <Pagination meta={meta} page={page} onPageChange={goToPage} />}
        </>
      )}

      <Dialog open={createOpen} onOpenChange={setCreateOpen}>
        <DialogContent className="max-w-2xl max-h-[85vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>New campaign</DialogTitle>
          </DialogHeader>
          <CampaignForm
            workspaceId={workspaceId}
            loading={createMutation.isPending}
            onCancel={() => setCreateOpen(false)}
            onSubmit={(data) => createMutation.mutate(data)}
          />
        </DialogContent>
      </Dialog>

      <ConfirmDialog
        open={!!deleteId}
        onOpenChange={(open) => !open && setDeleteId(null)}
        title="Delete this campaign?"
        description="The campaign is deleted for good. Its prompts stay as general prompts. This cannot be undone."
        confirmLabel="Delete"
        onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}

// One full-width record per campaign, so the brief can be read (spec 5.2).
function CampaignRow({ campaign, onDelete }: { campaign: Campaign; onDelete: () => void }) {
  const navigate = useNavigate()
  const status = STATUS[campaign.status] ?? STATUS.draft
  const values = [
    { label: 'Purpose', value: campaign.purpose ? PURPOSE_LABEL[campaign.purpose] ?? campaign.purpose : null },
    { label: 'Networks', value: (campaign.platforms ?? []).map(networkName).join(', ') || null },
    { label: 'Teams', value: (campaign.teams ?? []).map((t) => t.name).join(', ') || null },
    { label: 'Tags', value: (campaign.tags ?? []).join(', ') || null },
  ].filter((v) => v.value)
  const dates = campaign.start_date
    ? `Runs ${formatDate(campaign.start_date)}${campaign.end_date ? ` to ${formatDate(campaign.end_date)}` : ''}`
    : `Created ${formatDate(campaign.created_at)}`

  return (
    <li className="grid gap-4 border-b border-border-subtle py-6 md:grid-cols-[minmax(0,1fr)_minmax(0,320px)_auto] md:gap-8">
      <div className="min-w-0">
        <h2 className="text-lg font-semibold text-text-primary">
          <Link to={`/campaigns/${campaign.id}`} className="rounded-sm hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">
            {campaign.title}
          </Link>
        </h2>
        {campaign.description && <p className="mt-1 line-clamp-2 text-text-secondary">{campaign.description}</p>}
        <p className="mt-3 text-sm text-text-secondary">
          {dates} · {counted(campaign.assigned_user_count, 'member')} assigned
        </p>
      </div>

      {values.length > 0 ? (
        <dl className="grid grid-cols-[auto_minmax(0,1fr)] gap-x-5 gap-y-1.5 text-sm">
          {values.map((v) => (
            <div key={v.label} className="contents">
              <dt className="text-text-secondary">{v.label}</dt>
              <dd className="text-text-primary">{v.value}</dd>
            </div>
          ))}
        </dl>
      ) : <div className="hidden md:block" />}

      <div className="flex items-start gap-2 md:justify-end">
        <span className={`flex items-center gap-1.5 pt-1.5 text-sm font-medium ${status.text}`}>
          <span className={`h-2 w-2 rounded-full ${status.dot}`} aria-hidden />
          {status.label}
        </span>
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button variant="ghost" size="icon" className="h-9 w-9 text-text-secondary" aria-label={`More for ${campaign.title}`}>
              <EllipsisIcon className="h-4 w-4" aria-hidden />
            </Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            <DropdownMenuItem onSelect={() => navigate(`/campaigns/${campaign.id}`)}>Open</DropdownMenuItem>
            <RequireAdmin>
              <DropdownMenuItem className="text-status-negative-text" onSelect={onDelete}>Delete</DropdownMenuItem>
            </RequireAdmin>
          </DropdownMenuContent>
        </DropdownMenu>
      </div>
    </li>
  )
}
