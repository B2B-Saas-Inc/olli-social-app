import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { DataTable } from '@/components/shared/DataTable'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { Button } from '@/components/ui/button'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter,
} from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { useWorkspace } from '@/hooks/useWorkspace'
import { apiClient } from '@/api/client'
import { Users, UserPlus } from 'lucide-react'
import type { ColumnDef } from '@tanstack/react-table'
import type { Influencer, CreateInfluencerInput } from '@/types'

function useInfluencers(statusFilter?: string) {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['influencers', workspaceId, statusFilter],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/influencers`, {
        params: statusFilter ? { status: statusFilter } : undefined,
      })
      return (response.data.data || response.data.influencers || []) as Influencer[]
    },
    enabled: !!workspaceId,
  })
}

function useCreateInfluencer() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async (data: CreateInfluencerInput) => {
      const response = await apiClient.post(`/workspaces/${workspaceId}/influencers`, {
        influencer: data,
      })
      return response.data
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['influencers', workspaceId] })
    },
  })
}

function formatNumber(num: number): string {
  if (num >= 1_000_000) return `${(num / 1_000_000).toFixed(1)}M`
  if (num >= 1_000) return `${(num / 1_000).toFixed(1)}K`
  return num.toString()
}

const columns: ColumnDef<Influencer, unknown>[] = [
  {
    accessorKey: 'name',
    header: 'Name',
    cell: ({ row }) => (
      <span className="font-medium text-foreground">{row.original.name}</span>
    ),
  },
  {
    accessorKey: 'platform',
    header: 'Platform',
    cell: ({ row }) => (
      <span className="capitalize text-sm">{row.original.platform}</span>
    ),
  },
  {
    accessorKey: 'followers',
    header: 'Followers',
    cell: ({ row }) => formatNumber(row.original.followers),
  },
  {
    accessorKey: 'engagement_rate',
    header: 'Engagement Rate',
    cell: ({ row }) => `${row.original.engagement_rate.toFixed(2)}%`,
  },
  {
    accessorKey: 'status',
    header: 'Status',
    cell: ({ row }) => <StatusBadge status={row.original.status} />,
  },
  {
    accessorKey: 'last_post_date',
    header: 'Last Post',
    cell: ({ row }) =>
      row.original.last_post_date
        ? new Date(row.original.last_post_date).toLocaleDateString(undefined, {
            month: 'short',
            day: 'numeric',
            year: 'numeric',
          })
        : 'N/A',
  },
]

function AddInfluencerDialog({
  open,
  onOpenChange,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
}) {
  const createMutation = useCreateInfluencer()
  const [formData, setFormData] = useState<CreateInfluencerInput>({
    name: '',
    platform: 'linkedin',
    followers: 0,
    engagement_rate: 0,
    status: 'active',
  })

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    createMutation.mutate(formData, {
      onSuccess: () => {
        onOpenChange(false)
        setFormData({ name: '', platform: 'linkedin', followers: 0, engagement_rate: 0, status: 'active' })
      },
    })
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Add Influencer</DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-2">
            <Label htmlFor="inf-name">Name</Label>
            <Input
              id="inf-name"
              value={formData.name}
              onChange={(e) => setFormData((prev) => ({ ...prev, name: e.target.value }))}
              placeholder="Influencer name"
              required
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="inf-platform">Platform</Label>
            <Select
              value={formData.platform}
              onValueChange={(val) => setFormData((prev) => ({ ...prev, platform: val }))}
            >
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="linkedin">LinkedIn</SelectItem>
                <SelectItem value="twitter">Twitter/X</SelectItem>
                <SelectItem value="instagram">Instagram</SelectItem>
                <SelectItem value="youtube">YouTube</SelectItem>
                <SelectItem value="tiktok">TikTok</SelectItem>
              </SelectContent>
            </Select>
          </div>
          <div className="grid grid-cols-2 gap-4">
            <div className="space-y-2">
              <Label htmlFor="inf-followers">Followers</Label>
              <Input
                id="inf-followers"
                type="number"
                min="0"
                value={formData.followers || ''}
                onChange={(e) =>
                  setFormData((prev) => ({ ...prev, followers: parseInt(e.target.value || '0', 10) }))
                }
              />
            </div>
            <div className="space-y-2">
              <Label htmlFor="inf-engagement">Engagement Rate (%)</Label>
              <Input
                id="inf-engagement"
                type="number"
                min="0"
                step="0.01"
                value={formData.engagement_rate || ''}
                onChange={(e) =>
                  setFormData((prev) => ({
                    ...prev,
                    engagement_rate: parseFloat(e.target.value || '0'),
                  }))
                }
              />
            </div>
          </div>
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              Cancel
            </Button>
            <Button type="submit" disabled={createMutation.isPending}>
              {createMutation.isPending ? 'Adding...' : 'Add Influencer'}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

export default function InfluencerPage() {
  const [statusFilter, setStatusFilter] = useState<string | undefined>(undefined)
  const { data: influencers, isLoading } = useInfluencers(statusFilter)
  const [addDialogOpen, setAddDialogOpen] = useState(false)

  if (isLoading) {
    return <LoadingSpinner />
  }

  return (
    <div>
      <PageHeader
        title="Influencer Management"
        description="Manage and track your network of influencers and brand ambassadors"
        action={
          <Button onClick={() => setAddDialogOpen(true)}>
            <UserPlus className="h-4 w-4 mr-2" />
            Add Influencer
          </Button>
        }
      />

      {/* Filters */}
      <div className="flex items-center gap-3 mb-4">
        <Select
          value={statusFilter || 'all'}
          onValueChange={(val) => setStatusFilter(val === 'all' ? undefined : val)}
        >
          <SelectTrigger className="w-40">
            <SelectValue placeholder="Filter by status" />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="all">All Statuses</SelectItem>
            <SelectItem value="active">Active</SelectItem>
            <SelectItem value="inactive">Inactive</SelectItem>
          </SelectContent>
        </Select>
      </div>

      {!influencers || influencers.length === 0 ? (
        <EmptyState
          icon={Users}
          title="No influencers tracked yet"
          description="Add influencers to start tracking their performance and engagement metrics."
          actionLabel="Add Influencer"
          onAction={() => setAddDialogOpen(true)}
        />
      ) : (
        <DataTable columns={columns} data={influencers} />
      )}

      <AddInfluencerDialog open={addDialogOpen} onOpenChange={setAddDialogOpen} />
    </div>
  )
}
