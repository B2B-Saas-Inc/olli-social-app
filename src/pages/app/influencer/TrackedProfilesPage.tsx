import { useState } from 'react'
import toast from 'react-hot-toast'
import {
  Users, UserPlus, Trash2, Pencil, ExternalLink, Crown, Briefcase,
} from 'lucide-react'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { DataTable } from '@/components/shared/DataTable'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'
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
import {
  useTrackedProfiles,
  useCreateTrackedProfile,
  useDeleteTrackedProfile,
} from '@/hooks/useAnalytics'
import { formatDate, formatRelative, formatNumber } from '@/lib/utils'
import type { ColumnDef } from '@tanstack/react-table'
import type { TrackedProfile, CreateTrackedProfileInput } from '@/types/analytics'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

// ── Invite Status Badge ──

function InviteStatusBadge({ status }: { status: TrackedProfile['invite_status'] }) {
  const colors: Record<string, string> = {
    pending: 'bg-status-warning-subtle text-status-warning-text',
    invited: 'bg-status-info-subtle text-status-info-text',
    connected: 'bg-status-positive-subtle text-status-positive-text',
    declined: 'bg-status-negative-subtle text-status-negative-text',
  }
  return (
    <Badge variant="secondary" className={colors[status] || ''}>
      {status.charAt(0).toUpperCase() + status.slice(1)}
    </Badge>
  )
}

// ── VIPs Tab ──

function VIPsTab() {
  const { data: profiles, isLoading } = useTrackedProfiles('vip')
  const deleteMutation = useDeleteTrackedProfile()
  const [addOpen, setAddOpen] = useState(false)

  const handleDelete = (id: string) => {
    deleteMutation.mutate(id, {
      onSuccess: () => toast.success('VIP removed'),
      onError: () => toast.error('Failed to remove VIP'),
    })
  }

  const columns: ColumnDef<TrackedProfile, unknown>[] = [
    {
      accessorKey: 'display_name',
      header: 'Name',
      cell: ({ row }) => (
        <span className="font-medium">{row.original.display_name}</span>
      ),
    },
    {
      accessorKey: 'profile_url',
      header: 'LinkedIn URL',
      cell: ({ row }) =>
        row.original.profile_url ? (
          <a
            href={row.original.profile_url}
            target="_blank"
            rel="noopener noreferrer"
            className="text-primary hover:underline inline-flex items-center gap-1 text-sm"
          >
            Profile <ExternalLink className="h-3 w-3" />
          </a>
        ) : (
          <span className="text-muted-foreground text-sm">--</span>
        ),
    },
    {
      accessorKey: 'invite_status',
      header: 'Invite Status',
      cell: ({ row }) => <InviteStatusBadge status={row.original.invite_status} />,
    },
    {
      accessorKey: 'last_synced_at',
      header: 'Last Synced',
      cell: ({ row }) =>
        row.original.last_synced_at
          ? formatRelative(row.original.last_synced_at)
          : <span className="text-muted-foreground text-sm">Never</span>,
    },
    {
      id: 'actions',
      header: '',
      cell: ({ row }) => (
        <div className="flex items-center gap-1">
          <RequireAdmin>
            <Button
              variant="ghost"
              size="icon"
              className="h-8 w-8 text-muted-foreground hover:text-destructive"
              onClick={() => handleDelete(row.original.id)}
            >
              <Trash2 className="h-3.5 w-3.5" />
            </Button>
          </RequireAdmin>
        </div>
      ),
    },
  ]

  if (isLoading) return <LoadingSpinner />

  return (
    <>
      <div className="flex justify-end mb-4">
        <RequireAdmin>
          <Button onClick={() => setAddOpen(true)}>
            <UserPlus className="h-4 w-4 mr-2" />
            Add VIP
          </Button>
        </RequireAdmin>
      </div>

      {!profiles || profiles.length === 0 ? (
        <EmptyState
          icon={Crown}
          title="No VIPs tracked yet"
          description="Add VIP contacts to track their LinkedIn activity and engagement."
          actionLabel="Add VIP"
          onAction={() => setAddOpen(true)}
        />
      ) : (
        <DataTable columns={columns} data={profiles} />
      )}

      <AddProfileDialog
        open={addOpen}
        onOpenChange={setAddOpen}
        profileType="vip"
      />
    </>
  )
}

// ── Influencers Tab ──

const COMPENSATION_LABELS: Record<string, string> = {
  none: 'None',
  per_post: 'Per Post',
  per_impression: 'Per Impression',
  flat: 'Flat Rate',
}

function InfluencersTab() {
  const { data: profiles, isLoading } = useTrackedProfiles('influencer')
  const deleteMutation = useDeleteTrackedProfile()
  const [addOpen, setAddOpen] = useState(false)

  const handleDelete = (id: string) => {
    deleteMutation.mutate(id, {
      onSuccess: () => toast.success('Influencer removed'),
      onError: () => toast.error('Failed to remove influencer'),
    })
  }

  const columns: ColumnDef<TrackedProfile, unknown>[] = [
    {
      accessorKey: 'display_name',
      header: 'Name',
      cell: ({ row }) => (
        <span className="font-medium">{row.original.display_name}</span>
      ),
    },
    {
      accessorKey: 'campaign_name',
      header: 'Campaign',
      cell: ({ row }) =>
        row.original.campaign_name ? (
          <Badge variant="outline">{row.original.campaign_name}</Badge>
        ) : (
          <span className="text-muted-foreground text-sm">--</span>
        ),
    },
    {
      accessorKey: 'compensation_model',
      header: 'Compensation',
      cell: ({ row }) => (
        <span className="text-sm">
          {COMPENSATION_LABELS[row.original.compensation_model] || row.original.compensation_model}
        </span>
      ),
    },
    {
      accessorKey: 'compensation_rate',
      header: 'Rate',
      cell: ({ row }) => {
        const model = row.original.compensation_model
        const rate = row.original.compensation_rate
        if (model === 'none' || rate === 0) return <span className="text-muted-foreground">--</span>
        if (model === 'per_impression') return `$${rate.toFixed(4)}`
        return `$${rate.toFixed(2)}`
      },
    },
    {
      accessorKey: 'estimated_compensation',
      header: 'Est. Compensation',
      cell: ({ row }) => {
        const est = row.original.estimated_compensation
        return est > 0
          ? <span className="font-medium text-status-positive-text">${formatNumber(Math.round(est))}</span>
          : <span className="text-muted-foreground">--</span>
      },
    },
    {
      accessorKey: 'invite_status',
      header: 'Status',
      cell: ({ row }) => <InviteStatusBadge status={row.original.invite_status} />,
    },
    {
      accessorKey: 'last_synced_at',
      header: 'Last Synced',
      cell: ({ row }) =>
        row.original.last_synced_at
          ? formatRelative(row.original.last_synced_at)
          : <span className="text-muted-foreground text-sm">Never</span>,
    },
    {
      id: 'actions',
      header: '',
      cell: ({ row }) => (
        <div className="flex items-center gap-1">
          <RequireAdmin>
            <Button
              variant="ghost"
              size="icon"
              className="h-8 w-8 text-muted-foreground hover:text-destructive"
              onClick={() => handleDelete(row.original.id)}
            >
              <Trash2 className="h-3.5 w-3.5" />
            </Button>
          </RequireAdmin>
        </div>
      ),
    },
  ]

  if (isLoading) return <LoadingSpinner />

  return (
    <>
      <div className="flex justify-end mb-4">
        <RequireAdmin>
          <Button onClick={() => setAddOpen(true)}>
            <UserPlus className="h-4 w-4 mr-2" />
            Add Influencer
          </Button>
        </RequireAdmin>
      </div>

      {!profiles || profiles.length === 0 ? (
        <EmptyState
          icon={Briefcase}
          title="No influencers tracked yet"
          description="Add influencer partners to track their performance and manage compensation."
          actionLabel="Add Influencer"
          onAction={() => setAddOpen(true)}
        />
      ) : (
        <DataTable columns={columns} data={profiles} />
      )}

      <AddProfileDialog
        open={addOpen}
        onOpenChange={setAddOpen}
        profileType="influencer"
      />
    </>
  )
}

// ── Add Profile Dialog ──

function AddProfileDialog({
  open,
  onOpenChange,
  profileType,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  profileType: 'vip' | 'influencer'
}) {
  const createMutation = useCreateTrackedProfile()
  const [formData, setFormData] = useState<CreateTrackedProfileInput>({
    profile_type: profileType,
    display_name: '',
    linkedin_username: '',
    profile_url: '',
    email: '',
    compensation_model: 'none',
    compensation_rate: 0,
    campaign_id: '',
  })

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    createMutation.mutate(
      { ...formData, profile_type: profileType },
      {
        onSuccess: () => {
          onOpenChange(false)
          setFormData({
            profile_type: profileType,
            display_name: '',
            linkedin_username: '',
            profile_url: '',
            email: '',
            compensation_model: 'none',
            compensation_rate: 0,
            campaign_id: '',
          })
          toast.success(`${profileType === 'vip' ? 'VIP' : 'Influencer'} added`)
        },
        onError: () => toast.error(`Failed to add ${profileType}`),
      }
    )
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>
            Add {profileType === 'vip' ? 'VIP' : 'Influencer'}
          </DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-2">
            <Label htmlFor="tp-name">Display Name</Label>
            <Input
              id="tp-name"
              value={formData.display_name}
              onChange={(e) => setFormData((prev) => ({ ...prev, display_name: e.target.value }))}
              placeholder="Full name"
              required
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="tp-url">LinkedIn URL</Label>
            <Input
              id="tp-url"
              value={formData.profile_url || ''}
              onChange={(e) => setFormData((prev) => ({ ...prev, profile_url: e.target.value }))}
              placeholder="https://linkedin.com/in/username"
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="tp-username">LinkedIn Username</Label>
            <Input
              id="tp-username"
              value={formData.linkedin_username || ''}
              onChange={(e) => setFormData((prev) => ({ ...prev, linkedin_username: e.target.value }))}
              placeholder="username"
            />
          </div>
          <div className="space-y-2">
            <Label htmlFor="tp-email">Email (optional, for invite)</Label>
            <Input
              id="tp-email"
              type="email"
              value={formData.email || ''}
              onChange={(e) => setFormData((prev) => ({ ...prev, email: e.target.value }))}
              placeholder="email@example.com"
            />
          </div>

          {profileType === 'influencer' && (
            <>
              <div className="space-y-2">
                <Label>Compensation Model</Label>
                <Select
                  value={formData.compensation_model || 'none'}
                  onValueChange={(val) =>
                    setFormData((prev) => ({
                      ...prev,
                      compensation_model: val as CreateTrackedProfileInput['compensation_model'],
                    }))
                  }
                >
                  <SelectTrigger>
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    <SelectItem value="none">None</SelectItem>
                    <SelectItem value="per_post">Per Post</SelectItem>
                    <SelectItem value="per_impression">Per Impression</SelectItem>
                    <SelectItem value="flat">Flat Rate</SelectItem>
                  </SelectContent>
                </Select>
              </div>
              {formData.compensation_model !== 'none' && (
                <div className="space-y-2">
                  <Label htmlFor="tp-rate">Rate ($)</Label>
                  <Input
                    id="tp-rate"
                    type="number"
                    min="0"
                    step="0.01"
                    value={formData.compensation_rate || ''}
                    onChange={(e) =>
                      setFormData((prev) => ({
                        ...prev,
                        compensation_rate: parseFloat(e.target.value || '0'),
                      }))
                    }
                  />
                </div>
              )}
              <div className="space-y-2">
                <Label htmlFor="tp-campaign">Campaign ID (optional)</Label>
                <Input
                  id="tp-campaign"
                  value={formData.campaign_id || ''}
                  onChange={(e) => setFormData((prev) => ({ ...prev, campaign_id: e.target.value }))}
                  placeholder="Campaign to associate"
                />
              </div>
            </>
          )}

          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              Cancel
            </Button>
            <Button type="submit" disabled={createMutation.isPending}>
              {createMutation.isPending ? 'Adding...' : `Add ${profileType === 'vip' ? 'VIP' : 'Influencer'}`}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

// ── Main Page ──

export default function TrackedProfilesPage() {
  return (
    <div className="space-y-6">
      <PageHeader
        title="Partnerships"
        description="Manage VIP contacts and influencer relationships"
      />

      <Tabs defaultValue="vips">
        <TabsList>
          <TabsTrigger value="vips">
            <Crown className="h-4 w-4 mr-1" />
            VIPs
          </TabsTrigger>
          <TabsTrigger value="influencers">
            <Briefcase className="h-4 w-4 mr-1" />
            Influencers
          </TabsTrigger>
        </TabsList>

        <TabsContent value="vips" className="mt-6">
          <VIPsTab />
        </TabsContent>

        <TabsContent value="influencers" className="mt-6">
          <InfluencersTab />
        </TabsContent>
      </Tabs>
    </div>
  )
}
