import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { DataTable } from '@/components/shared/DataTable'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter,
} from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { useWorkspace } from '@/hooks/useWorkspace'
import { apiClient } from '@/api/client'
import { Gift, Trophy, Star, DollarSign } from 'lucide-react'
import type { ColumnDef } from '@tanstack/react-table'
import type { Incentive, IncentiveStats, CreateIncentiveInput } from '@/types'

function useIncentives() {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['incentives', workspaceId],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/incentives`)
      return (response.data.data || response.data.incentives || []) as Incentive[]
    },
    enabled: !!workspaceId,
  })
}

function useIncentiveStats() {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['incentive-stats', workspaceId],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/incentives/stats`)
      return (response.data.data || response.data) as IncentiveStats
    },
    enabled: !!workspaceId,
  })
}

function useCreateIncentive() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async (data: CreateIncentiveInput) => {
      const response = await apiClient.post(`/workspaces/${workspaceId}/incentives`, {
        incentive: data,
      })
      return response.data
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['incentives', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['incentive-stats', workspaceId] })
    },
  })
}

const columns: ColumnDef<Incentive, unknown>[] = [
  {
    accessorKey: 'member_name',
    header: 'Member',
    cell: ({ row }) => (
      <span className="font-medium text-foreground">{row.original.member_name}</span>
    ),
  },
  {
    accessorKey: 'achievement',
    header: 'Achievement',
  },
  {
    accessorKey: 'reward',
    header: 'Reward',
    cell: ({ row }) => (
      <span className="text-sm">{row.original.reward}</span>
    ),
  },
  {
    accessorKey: 'reward_value_cents',
    header: 'Value',
    cell: ({ row }) => (
      <span className="text-sm font-medium">
        ${(row.original.reward_value_cents / 100).toFixed(2)}
      </span>
    ),
  },
  {
    accessorKey: 'date_awarded',
    header: 'Date Awarded',
    cell: ({ row }) =>
      new Date(row.original.date_awarded).toLocaleDateString(undefined, {
        year: 'numeric',
        month: 'short',
        day: 'numeric',
      }),
  },
]

function CreateIncentiveDialog({
  open,
  onOpenChange,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
}) {
  const createMutation = useCreateIncentive()
  const [formData, setFormData] = useState<CreateIncentiveInput>({
    member_id: '',
    achievement: '',
    reward: '',
    reward_value_cents: 0,
  })

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    createMutation.mutate(formData, {
      onSuccess: () => {
        onOpenChange(false)
        setFormData({ member_id: '', achievement: '', reward: '', reward_value_cents: 0 })
      },
    })
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Create Incentive</DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-2">
            <Label htmlFor="member_id">Member ID</Label>
            <Input
              id="member_id"
              value={formData.member_id}
              onChange={(e) => setFormData((prev) => ({ ...prev, member_id: e.target.value }))}
              placeholder="Enter member ID"
              required
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="achievement">Achievement</Label>
            <Input
              id="achievement"
              value={formData.achievement}
              onChange={(e) => setFormData((prev) => ({ ...prev, achievement: e.target.value }))}
              placeholder="e.g., Top Content Creator"
              required
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="reward">Reward</Label>
            <Input
              id="reward"
              value={formData.reward}
              onChange={(e) => setFormData((prev) => ({ ...prev, reward: e.target.value }))}
              placeholder="e.g., $50 Gift Card"
              required
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="value">Value (USD)</Label>
            <Input
              id="value"
              type="number"
              min="0"
              step="0.01"
              value={(formData.reward_value_cents / 100).toFixed(2)}
              onChange={(e) =>
                setFormData((prev) => ({
                  ...prev,
                  reward_value_cents: Math.round(parseFloat(e.target.value || '0') * 100),
                }))
              }
              placeholder="50.00"
              required
            />
          </div>
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              Cancel
            </Button>
            <Button type="submit" disabled={createMutation.isPending}>
              {createMutation.isPending ? 'Creating...' : 'Create Incentive'}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

export default function IncentivesPage() {
  const { data: incentives, isLoading } = useIncentives()
  const { data: stats } = useIncentiveStats()
  const [createDialogOpen, setCreateDialogOpen] = useState(false)

  if (isLoading) {
    return <LoadingSpinner />
  }

  const statCards = [
    {
      title: 'Total Rewards Given',
      value: stats?.total_rewards_given ?? 0,
      icon: Gift,
    },
    {
      title: 'Active Incentives',
      value: stats?.active_incentives ?? 0,
      icon: Star,
    },
    {
      title: 'Total Value',
      value: stats ? `$${(stats.total_reward_value_cents / 100).toFixed(0)}` : '$0',
      icon: DollarSign,
    },
    {
      title: 'Top Earner',
      value: stats?.top_earner?.name ?? 'N/A',
      icon: Trophy,
    },
  ]

  return (
    <div>
      <PageHeader
        title="Incentives"
        description="Reward your top performers and track incentive programs"
        action={
          <Button onClick={() => setCreateDialogOpen(true)}>
            Create Incentive
          </Button>
        }
      />

      {/* Stats Cards */}
      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-4 mb-6">
        {statCards.map((stat) => (
          <Card key={stat.title}>
            <CardHeader className="flex flex-row items-center justify-between pb-2">
              <CardTitle className="text-sm font-medium text-muted-foreground">
                {stat.title}
              </CardTitle>
              <stat.icon className="h-4 w-4 text-muted-foreground" />
            </CardHeader>
            <CardContent>
              <div className="text-2xl font-bold">{stat.value}</div>
            </CardContent>
          </Card>
        ))}
      </div>

      {/* Incentives Table */}
      {!incentives || incentives.length === 0 ? (
        <EmptyState
          icon={Gift}
          title="No incentives yet"
          description="Reward your top performers - create your first incentive to get started."
          actionLabel="Create Incentive"
          onAction={() => setCreateDialogOpen(true)}
        />
      ) : (
        <DataTable columns={columns} data={incentives} />
      )}

      <CreateIncentiveDialog open={createDialogOpen} onOpenChange={setCreateDialogOpen} />
    </div>
  )
}
