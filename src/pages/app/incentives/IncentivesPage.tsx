import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import {
  Gift, Trophy, Star, DollarSign, Award, Check, X, Package,
} from 'lucide-react'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { DataTable } from '@/components/shared/DataTable'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter,
} from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import {
  useIncentiveRewards,
  usePointBalance,
  usePointRedemptions,
  useRedeemReward,
  useCreateReward,
  useUpdateRedemption,
} from '@/hooks/useAnalytics'
import { formatNumber, formatDate, cn } from '@/lib/utils'
import type { ColumnDef } from '@tanstack/react-table'
import type {
  IncentiveReward,
  PointRedemption,
  CreateRewardInput,
} from '@/types/analytics'

// ── Points Balance Card ──

function PointsBalanceCard() {
  const { data: balance, isLoading } = usePointBalance()

  if (isLoading) return null

  return (
    <div className="grid gap-4 sm:grid-cols-3">
      <Card>
        <CardHeader className="flex flex-row items-center justify-between pb-2">
          <CardTitle className="text-sm font-medium text-muted-foreground">Total Earned</CardTitle>
          <Trophy className="h-4 w-4 text-muted-foreground" />
        </CardHeader>
        <CardContent>
          <div className="text-2xl font-bold">{formatNumber(balance?.total_earned ?? 0)}</div>
          <p className="text-xs text-muted-foreground">lifetime points</p>
        </CardContent>
      </Card>
      <Card>
        <CardHeader className="flex flex-row items-center justify-between pb-2">
          <CardTitle className="text-sm font-medium text-muted-foreground">Available</CardTitle>
          <Star className="h-4 w-4 text-muted-foreground" />
        </CardHeader>
        <CardContent>
          <div className="text-2xl font-bold text-primary">{formatNumber(balance?.available_points ?? 0)}</div>
          <p className="text-xs text-muted-foreground">points to spend</p>
        </CardContent>
      </Card>
      <Card>
        <CardHeader className="flex flex-row items-center justify-between pb-2">
          <CardTitle className="text-sm font-medium text-muted-foreground">Redeemed</CardTitle>
          <Gift className="h-4 w-4 text-muted-foreground" />
        </CardHeader>
        <CardContent>
          <div className="text-2xl font-bold">{formatNumber(balance?.total_redeemed ?? 0)}</div>
          <p className="text-xs text-muted-foreground">points spent</p>
        </CardContent>
      </Card>
    </div>
  )
}

// ── Rewards Catalog ──

function RewardCard({ reward, userPoints }: { reward: IncentiveReward; userPoints: number }) {
  const redeemMutation = useRedeemReward()
  const canRedeem = reward.available && userPoints >= reward.point_cost

  const handleRedeem = () => {
    redeemMutation.mutate(reward.id, {
      onSuccess: () => toast.success(`Redeemed "${reward.name}"!`),
      onError: () => toast.error('Failed to redeem reward'),
    })
  }

  return (
    <Card className="flex flex-col">
      <CardHeader className="pb-3">
        <div className="flex items-center justify-between">
          <CardTitle className="text-base">{reward.name}</CardTitle>
          {!reward.available && (
            <Badge variant="secondary" className="bg-status-negative-subtle text-status-negative-text text-xs">Unavailable</Badge>
          )}
        </div>
        {reward.description && (
          <p className="text-sm text-muted-foreground">{reward.description}</p>
        )}
      </CardHeader>
      <CardContent className="flex-1 flex flex-col justify-end gap-3">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-1">
            <Star className="h-4 w-4 text-status-warning-text" />
            <span className="font-bold">{formatNumber(reward.point_cost)}</span>
            <span className="text-xs text-muted-foreground">pts</span>
          </div>
          {reward.remaining != null && (
            <span className="text-xs text-muted-foreground">
              {reward.remaining} left
            </span>
          )}
        </div>
        <Button
          onClick={handleRedeem}
          disabled={!canRedeem || redeemMutation.isPending}
          size="sm"
          className="w-full"
        >
          {redeemMutation.isPending ? 'Redeeming...' : 'Redeem'}
        </Button>
      </CardContent>
    </Card>
  )
}

function RewardsCatalog() {
  const { data: rewards, isLoading } = useIncentiveRewards()
  const { data: balance } = usePointBalance()
  const userPoints = balance?.available_points ?? 0

  if (isLoading) return <LoadingSpinner />

  if (!rewards || rewards.length === 0) {
    return (
      <EmptyState
        icon={Gift}
        title="No rewards available"
        description="Check back later for new rewards in the catalog."
      />
    )
  }

  return (
    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
      {rewards.map((reward) => (
        <RewardCard key={reward.id} reward={reward} userPoints={userPoints} />
      ))}
    </div>
  )
}

// ── My Redemptions ──

const myRedemptionColumns: ColumnDef<PointRedemption, unknown>[] = [
  {
    accessorKey: 'reward.name',
    header: 'Reward',
    cell: ({ row }) => (
      <span className="font-medium">{row.original.reward.name}</span>
    ),
  },
  {
    accessorKey: 'points_spent',
    header: 'Points',
    cell: ({ row }) => formatNumber(row.original.points_spent),
  },
  {
    accessorKey: 'status',
    header: 'Status',
    cell: ({ row }) => <StatusBadge status={row.original.status} />,
  },
  {
    accessorKey: 'created_at',
    header: 'Date',
    cell: ({ row }) => formatDate(row.original.created_at),
  },
]

// ── Admin Redemptions ──

function AdminRedemptionsTable() {
  const { data: redemptions, isLoading } = usePointRedemptions('all')
  const updateMutation = useUpdateRedemption()

  const handleAction = (redemptionId: string, action: 'approve' | 'reject' | 'fulfill') => {
    updateMutation.mutate(
      { redemptionId, action },
      {
        onSuccess: () => toast.success(`Redemption ${action}d`),
        onError: () => toast.error(`Failed to ${action} redemption`),
      }
    )
  }

  if (isLoading) return <LoadingSpinner />

  if (!redemptions || redemptions.length === 0) {
    return (
      <EmptyState
        icon={Package}
        title="No redemptions"
        description="Member reward redemptions will appear here."
      />
    )
  }

  const columns: ColumnDef<PointRedemption, unknown>[] = [
    {
      accessorKey: 'user.name',
      header: 'Member',
      cell: ({ row }) => (
        <span className="font-medium">{row.original.user.name}</span>
      ),
    },
    {
      accessorKey: 'reward.name',
      header: 'Reward',
      cell: ({ row }) => row.original.reward.name,
    },
    {
      accessorKey: 'points_spent',
      header: 'Points',
      cell: ({ row }) => formatNumber(row.original.points_spent),
    },
    {
      accessorKey: 'status',
      header: 'Status',
      cell: ({ row }) => <StatusBadge status={row.original.status} />,
    },
    {
      accessorKey: 'created_at',
      header: 'Date',
      cell: ({ row }) => formatDate(row.original.created_at),
    },
    {
      id: 'actions',
      header: 'Actions',
      cell: ({ row }) => {
        const r = row.original
        return (
          <div className="flex items-center gap-1">
            {r.status === 'pending' && (
              <>
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => handleAction(r.id, 'approve')}
                  disabled={updateMutation.isPending}
                  className="h-7 text-xs"
                >
                  <Check className="h-3 w-3 mr-1" />
                  Approve
                </Button>
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => handleAction(r.id, 'reject')}
                  disabled={updateMutation.isPending}
                  className="h-7 text-xs text-destructive hover:text-destructive"
                >
                  <X className="h-3 w-3 mr-1" />
                  Reject
                </Button>
              </>
            )}
            {r.status === 'approved' && (
              <Button
                variant="outline"
                size="sm"
                onClick={() => handleAction(r.id, 'fulfill')}
                disabled={updateMutation.isPending}
                className="h-7 text-xs"
              >
                <Package className="h-3 w-3 mr-1" />
                Fulfill
              </Button>
            )}
          </div>
        )
      },
    },
  ]

  return <DataTable columns={columns} data={redemptions} />
}

// ── Add Reward Dialog ──

const REWARD_TYPES = [
  { value: 'gift_card', label: 'Gift Card' },
  { value: 'swag', label: 'Swag / Merchandise' },
  { value: 'experience', label: 'Experience' },
  { value: 'donation', label: 'Charitable Donation' },
  { value: 'custom', label: 'Custom' },
]

function AddRewardDialog({
  open,
  onOpenChange,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
}) {
  const createMutation = useCreateReward()
  const [formData, setFormData] = useState<CreateRewardInput>({
    name: '',
    description: '',
    reward_type: 'gift_card',
    point_cost: 100,
    quantity_available: null,
  })

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    createMutation.mutate(formData, {
      onSuccess: () => {
        onOpenChange(false)
        setFormData({ name: '', description: '', reward_type: 'gift_card', point_cost: 100, quantity_available: null })
        toast.success('Reward created')
      },
      onError: () => toast.error('Failed to create reward'),
    })
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Add Reward</DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-2">
            <Label htmlFor="reward-name">Name</Label>
            <Input
              id="reward-name"
              value={formData.name}
              onChange={(e) => setFormData((prev) => ({ ...prev, name: e.target.value }))}
              placeholder="e.g., $50 Amazon Gift Card"
              required
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="reward-desc">Description</Label>
            <Input
              id="reward-desc"
              value={formData.description || ''}
              onChange={(e) => setFormData((prev) => ({ ...prev, description: e.target.value }))}
              placeholder="Optional description"
            />
          </div>
          <div className="space-y-2">
            <Label>Reward Type</Label>
            <Select
              value={formData.reward_type}
              onValueChange={(val) => setFormData((prev) => ({ ...prev, reward_type: val }))}
            >
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {REWARD_TYPES.map((t) => (
                  <SelectItem key={t.value} value={t.value}>{t.label}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div className="grid grid-cols-2 gap-4">
            <div className="space-y-2">
              <Label htmlFor="reward-cost">Point Cost</Label>
              <Input
                id="reward-cost"
                type="number"
                min="1"
                value={formData.point_cost}
                onChange={(e) => setFormData((prev) => ({ ...prev, point_cost: parseInt(e.target.value || '0', 10) }))}
                required
              />
            </div>
            <div className="space-y-2">
              <Label htmlFor="reward-qty">Quantity (optional)</Label>
              <Input
                id="reward-qty"
                type="number"
                min="0"
                value={formData.quantity_available ?? ''}
                onChange={(e) => setFormData((prev) => ({
                  ...prev,
                  quantity_available: e.target.value ? parseInt(e.target.value, 10) : null,
                }))}
                placeholder="Unlimited"
              />
            </div>
          </div>
          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              Cancel
            </Button>
            <Button type="submit" disabled={createMutation.isPending}>
              {createMutation.isPending ? 'Creating...' : 'Create Reward'}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

// ── Main Page ──

export default function IncentivesPage() {
  const { isAdmin } = useRole()
  const { data: myRedemptions, isLoading: myRedemptionsLoading } = usePointRedemptions('mine')
  const [addRewardOpen, setAddRewardOpen] = useState(false)
  const [view, setView] = useState<'member' | 'admin'>(isAdmin ? 'admin' : 'member')

  return (
    <div className="space-y-6">
      <PageHeader
        title="Incentives"
        description="Earn points and redeem rewards for your advocacy efforts"
        action={
          isAdmin ? (
            <div className="flex items-center gap-2">
              <Tabs value={view} onValueChange={(v) => setView(v as 'member' | 'admin')}>
                <TabsList>
                  <TabsTrigger value="member">Member View</TabsTrigger>
                  <TabsTrigger value="admin">Admin View</TabsTrigger>
                </TabsList>
              </Tabs>
              {view === 'admin' && (
                <Button onClick={() => setAddRewardOpen(true)}>
                  <Gift className="h-4 w-4 mr-2" />
                  Add Reward
                </Button>
              )}
            </div>
          ) : undefined
        }
      />

      {view === 'member' ? (
        <>
          {/* Points Balance */}
          <PointsBalanceCard />

          {/* Rewards Catalog */}
          <div>
            <h3 className="font-semibold text-lg mb-4">Rewards Catalog</h3>
            <RewardsCatalog />
          </div>

          {/* My Redemptions */}
          <div>
            <h3 className="font-semibold text-lg mb-4">My Redemptions</h3>
            {myRedemptionsLoading ? (
              <LoadingSpinner />
            ) : !myRedemptions || myRedemptions.length === 0 ? (
              <Card>
                <CardContent className="p-8 text-center text-muted-foreground">
                  No redemptions yet. Browse the catalog above to redeem your points.
                </CardContent>
              </Card>
            ) : (
              <DataTable columns={myRedemptionColumns} data={myRedemptions} />
            )}
          </div>
        </>
      ) : (
        <>
          {/* Admin: All Redemptions */}
          <div>
            <h3 className="font-semibold text-lg mb-4">All Redemptions</h3>
            <AdminRedemptionsTable />
          </div>

          {/* Admin: Rewards Catalog */}
          <div>
            <h3 className="font-semibold text-lg mb-4">Rewards Catalog</h3>
            <RewardsCatalog />
          </div>
        </>
      )}

      <AddRewardDialog open={addRewardOpen} onOpenChange={setAddRewardOpen} />
    </div>
  )
}
