import { apiValidationMessage } from '@/utils/apiError'
import { useState } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { Plus, Target, MoreHorizontal, Pencil, Trash2 } from 'lucide-react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePostHog } from '@/hooks/usePostHog'
import { campaignsApi } from '@/api/campaigns'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { EmptyState } from '@/components/shared/EmptyState'
import { SearchInput } from '@/components/shared/SearchInput'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Pagination } from '@/components/shared/Pagination'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle,
} from '@/components/ui/dialog'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { formatDate } from '@/lib/utils'
import { usePagination } from '@/hooks/usePagination'
import { useDebounce } from '@/hooks/useDebounce'
import { CampaignForm } from './CampaignForm'
import type { Campaign, CreateCampaignInput } from '@/types'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

const PURPOSE_COLORS: Record<string, string> = {
  awareness: 'bg-status-info-subtle text-status-info-text',
  engagement: 'bg-status-positive-subtle text-status-positive-text',
  conversion: 'bg-status-warning-subtle text-status-warning-text',
  nurture: 'bg-fill-selected text-text-primary',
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

  return (
    <div className="space-y-6">
      <PageHeader
        title="Campaigns"
        description="Organize and track your content campaigns"
        action={
          <RequireAdmin>
            <Button onClick={() => setCreateOpen(true)}>
              <Plus className="h-4 w-4 mr-2" />
              New Campaign
            </Button>
          </RequireAdmin>
        }
      />

      <div className="flex items-center gap-4">
        <SearchInput
          onSearch={setSearch}
          placeholder="Search campaigns..."
          className="max-w-sm"
        />
      </div>

      {campaignsQuery.isLoading ? (
        <LoadingSpinner />
      ) : campaigns.length === 0 ? (
        <EmptyState
          icon={Target}
          title="No campaigns yet"
          description={
            debouncedSearch
              ? 'No campaigns match your search.'
              : 'Create your first campaign to start organizing content.'
          }
          actionLabel={debouncedSearch ? undefined : 'Create Campaign'}
          onAction={debouncedSearch ? undefined : () => setCreateOpen(true)}
        />
      ) : (
        <>
          <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
            {campaigns.map((campaign) => (
              <CampaignCard
                key={campaign.id}
                campaign={campaign}

                onDelete={() => setDeleteId(campaign.id)}
              />
            ))}
          </div>
          {meta && <Pagination meta={meta} page={page} onPageChange={goToPage} />}
        </>
      )}

      <Dialog open={createOpen} onOpenChange={setCreateOpen}>
        <DialogContent className="max-w-2xl max-h-[85vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Create Campaign</DialogTitle>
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
        title="Delete Campaign"
        description="Are you sure you want to delete this campaign? This action cannot be undone."
        confirmLabel="Delete"
        onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}

function CampaignCard({
  campaign,
  onDelete,
}: {
  campaign: Campaign
  onDelete: () => void
}) {
  const navigate = useNavigate()

  return (
    <Card
      className="cursor-pointer hover:border-primary/50 transition-colors"
      onClick={() => navigate(`/campaigns/${campaign.id}`)}
    >
      <CardContent className="p-5 space-y-3">
        <div className="flex items-start justify-between">
          <h3 className="font-semibold text-sm line-clamp-1 flex-1 mr-2">{campaign.title}</h3>
          <DropdownMenu>
            <DropdownMenuTrigger asChild>
              <Button
                variant="ghost"
                size="icon"
                className="h-7 w-7 shrink-0"
                onClick={(e) => e.stopPropagation()}
              >
                <MoreHorizontal className="h-4 w-4" />
              </Button>
            </DropdownMenuTrigger>
            <DropdownMenuContent align="end">
              <DropdownMenuItem
                onClick={(e) => {
                  e.stopPropagation()
                  navigate(`/campaigns/${campaign.id}`)
                }}
              >
                <Pencil className="h-4 w-4 mr-2" />
                View
              </DropdownMenuItem>
              <RequireAdmin>
                <DropdownMenuItem
                  className="text-destructive"
                  onClick={(e) => {
                    e.stopPropagation()
                    onDelete()
                  }}
                >
                  <Trash2 className="h-4 w-4 mr-2" />
                  Delete
                </DropdownMenuItem>
              </RequireAdmin>
            </DropdownMenuContent>
          </DropdownMenu>
        </div>

        {campaign.description && (
          <p className="text-xs text-muted-foreground line-clamp-2">{campaign.description}</p>
        )}

        <div className="flex flex-wrap gap-1">
          <StatusBadge status={campaign.status} />
          {campaign.purpose && (
            <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-xs font-medium ${PURPOSE_COLORS[campaign.purpose] ?? ''}`}>
              {campaign.purpose}
            </span>
          )}
        </div>

        {(campaign.platforms?.length ?? 0) > 0 && (
          <div className="flex flex-wrap gap-1">
            {campaign.platforms!.map((p) => (
              <Badge key={p} variant="outline" className="text-xs">{p}</Badge>
            ))}
          </div>
        )}

        {(campaign.tags?.length ?? 0) > 0 && (
          <div className="flex flex-wrap gap-1">
            {campaign.tags!.slice(0, 3).map((tag) => (
              <Badge key={tag} variant="secondary" className="text-xs">{tag}</Badge>
            ))}
            {campaign.tags!.length > 3 && (
              <Badge variant="secondary" className="text-xs">+{campaign.tags!.length - 3}</Badge>
            )}
          </div>
        )}

        {(campaign.teams?.length ?? 0) > 0 && (
          <p className="text-xs text-muted-foreground">
            Teams: {campaign.teams!.map((t) => t.name).join(', ')}
          </p>
        )}

        <div className="flex items-center justify-between text-xs text-muted-foreground pt-1 border-t">
          {campaign.start_date ? (
            <span>{formatDate(campaign.start_date)}{campaign.end_date ? ` → ${formatDate(campaign.end_date)}` : ''}</span>
          ) : (
            <span>{formatDate(campaign.created_at)}</span>
          )}
          <span>{campaign.assigned_user_count} assigned</span>
        </div>
      </CardContent>
    </Card>
  )
}
