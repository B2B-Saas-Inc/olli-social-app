import { useState } from 'react'
import { useParams, useNavigate } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { ArrowLeft, Ban, CheckCircle, UserCheck, ExternalLink } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import type { WorkspaceDetail } from '@/types/admin'

function formatCents(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`
}

function HealthBar({ score }: { score: number | null }) {
  if (score === null || score === undefined) return <span className="text-sm text-muted-foreground">N/A</span>
  const color = score >= 80 ? 'bg-status-positive-fill' : score >= 50 ? 'bg-status-warning-icon' : 'bg-status-negative-fill'
  return (
    <div className="flex items-center gap-2">
      <div className="h-2 w-24 rounded-full bg-surface-skeleton">
        <div className={`h-2 rounded-full ${color}`} style={{ width: `${score}%` }} />
      </div>
      <span className="text-sm font-medium">{score}</span>
    </div>
  )
}

export default function WorkspaceDetailPage() {
  const { id } = useParams<{ id: string }>()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [selectedPlanId, setSelectedPlanId] = useState<string>('')
  const [memberLimit, setMemberLimit] = useState<string>('')
  const [selectedMemberId, setSelectedMemberId] = useState<string>('')

  const { data: ws, isLoading } = useQuery({
    queryKey: ['admin', 'workspace', id],
    queryFn: () => adminApi.getWorkspaceDetail(id!),
    enabled: !!id,
  })

  const plansQ = useQuery({
    queryKey: ['admin', 'subscription_plans'],
    queryFn: () => adminApi.listPlans(),
  })

  const suspendMut = useMutation({
    mutationFn: () => adminApi.suspendWorkspace(id!, 'Suspended by admin'),
    onSuccess: () => { queryClient.invalidateQueries({ queryKey: ['admin', 'workspace', id] }); toast.success('Workspace suspended') },
  })

  const unsuspendMut = useMutation({
    mutationFn: () => adminApi.unsuspendWorkspace(id!),
    onSuccess: () => { queryClient.invalidateQueries({ queryKey: ['admin', 'workspace', id] }); toast.success('Workspace unsuspended') },
  })

  // Resolve which member to impersonate: selected dropdown value, or fall back to owner
  const impersonateTargetId = selectedMemberId || ws?.owner?.id || ''

  const impersonateMut = useMutation({
    mutationFn: () => {
      const userId = impersonateTargetId !== ws?.owner?.id ? impersonateTargetId : undefined
      return adminApi.impersonateWorkspace(id!, userId)
    },
    onSuccess: (data) => {
      // Save admin token for later restoration
      localStorage.setItem('olli_admin_token', localStorage.getItem('olli_jwt') || '')

      // Set impersonated user's token
      localStorage.setItem('olli_jwt', data.token)

      // Store impersonation metadata for banner display and auto-revert
      const meta = {
        email: data.user.email,
        workspaceName: ws?.name ?? 'Unknown workspace',
        expiresAt: data.expires_at,
        workspaceId: data.workspace_id,
      }
      localStorage.setItem('olli_impersonation_meta', JSON.stringify(meta))

      toast.success(`Impersonating ${data.user.email}`)

      // Navigate to the app (hard navigation to reset all state)
      window.location.href = '/'
    },
  })

  const overridePlanMut = useMutation({
    mutationFn: ({ planId, userCount }: { planId: string; userCount?: number }) =>
      adminApi.updateWorkspaceSubscription(id!, planId, userCount),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'workspace', id] })
      toast.success('Subscription updated')
    },
    onError: (err: any) => {
      const message = err?.response?.data?.error?.message || 'Failed to update subscription'
      toast.error(message)
    },
  })

  if (isLoading || !ws) {
    return <div className="flex items-center justify-center h-64"><p className="text-muted-foreground">Loading...</p></div>
  }

  // Build a display label for the selected impersonation target
  const selectedMember = (ws.members || []).find((m) => m.id === impersonateTargetId)
  const impersonateLabel = selectedMember
    ? `${selectedMember.display_name || selectedMember.email.split('@')[0]} (${selectedMember.role})`
    : 'Owner'

  return (
    <div>
      <button onClick={() => navigate('/superadmin/workspaces')} className="flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground mb-4">
        <ArrowLeft className="h-4 w-4" /> Back to Workspaces
      </button>

      <div className="flex items-start justify-between mb-6">
        <div>
          <h1 className="text-2xl font-bold">{ws.name}</h1>
          <p className="text-sm text-muted-foreground">{ws.slug}</p>
          <div className="flex items-center gap-2 mt-2">
            {ws.subscription?.plan_name && <Badge variant="secondary">{ws.subscription.plan_name}</Badge>}
            {ws.suspended && <Badge variant="destructive">Suspended</Badge>}
            <HealthBar score={ws.health_score} />
          </div>
        </div>
        <div className="flex items-center gap-2">
          {/* Member selector for impersonation */}
          <Select
            value={impersonateTargetId}
            onValueChange={setSelectedMemberId}
          >
            <SelectTrigger className="w-48">
              <SelectValue placeholder="Select member..." />
            </SelectTrigger>
            <SelectContent>
              {(ws.members || []).map((m) => (
                <SelectItem key={m.id} value={m.id}>
                  {m.display_name || m.email.split('@')[0]}
                  {m.role === 'owner' ? ' (owner)' : ` (${m.role})`}
                </SelectItem>
              ))}
            </SelectContent>
          </Select>

          <Button
            variant="outline"
            size="sm"
            onClick={() => impersonateMut.mutate()}
            disabled={impersonateMut.isPending || !impersonateTargetId}
          >
            <UserCheck className="h-4 w-4 mr-1" /> Impersonate
          </Button>

          {ws.suspended ? (
            <Button variant="outline" size="sm" onClick={() => unsuspendMut.mutate()} disabled={unsuspendMut.isPending}>
              <CheckCircle className="h-4 w-4 mr-1" /> Unsuspend
            </Button>
          ) : (
            <Button variant="destructive" size="sm" onClick={() => suspendMut.mutate()} disabled={suspendMut.isPending}>
              <Ban className="h-4 w-4 mr-1" /> Suspend
            </Button>
          )}
        </div>
      </div>

      <Tabs defaultValue="overview">
        <TabsList>
          <TabsTrigger value="overview">Overview</TabsTrigger>
          <TabsTrigger value="members">Members</TabsTrigger>
          <TabsTrigger value="subscription">Subscription</TabsTrigger>
          <TabsTrigger value="integrations">Integrations</TabsTrigger>
          <TabsTrigger value="ai-usage">AI Usage</TabsTrigger>
          <TabsTrigger value="billing">Billing</TabsTrigger>
        </TabsList>

        <TabsContent value="overview" className="mt-4">
          <div className="grid gap-4 md:grid-cols-4 mb-6">
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Members</p><p className="text-2xl font-bold">{ws.active_member_count}</p></CardContent></Card>
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Integrations</p><p className="text-2xl font-bold">{ws.integrations?.length ?? 0}</p></CardContent></Card>
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">AI Requests</p><p className="text-2xl font-bold">{ws.ai_usage?.requests_this_month ?? 0}</p></CardContent></Card>
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">AI Cost</p><p className="text-2xl font-bold">{formatCents(ws.ai_usage?.cost_cents_this_month ?? 0)}</p></CardContent></Card>
          </div>
          <Card>
            <CardHeader><CardTitle>Details</CardTitle></CardHeader>
            <CardContent>
              <div className="grid grid-cols-2 gap-4 text-sm">
                <div><span className="text-muted-foreground">Created:</span> {new Date(ws.created_at).toLocaleDateString()}</div>
                <div><span className="text-muted-foreground">Owner:</span> {ws.owner?.email ?? 'N/A'}</div>
                <div><span className="text-muted-foreground">Domain:</span> {ws.domain ?? 'None'} {ws.domain_verified && <Badge variant="outline" className="ml-1">Verified</Badge>}</div>
                <div><span className="text-muted-foreground">Health Score:</span> <HealthBar score={ws.health_score} /></div>
              </div>
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="members" className="mt-4">
          <Card>
            <CardHeader><CardTitle>Members ({ws.members?.length ?? 0})</CardTitle></CardHeader>
            <CardContent>
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>User</TableHead>
                    <TableHead>Email</TableHead>
                    <TableHead>Role</TableHead>
                    <TableHead>Joined</TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {(ws.members || []).map((m) => (
                    <TableRow key={m.id} className="cursor-pointer hover:bg-muted/50" onClick={() => navigate(`/superadmin/users/${m.id}`)}>
                      <TableCell className="font-medium">{m.display_name || m.email.split('@')[0]}</TableCell>
                      <TableCell>{m.email}</TableCell>
                      <TableCell><Badge variant={m.role === 'owner' ? 'default' : 'secondary'}>{m.role}</Badge></TableCell>
                      <TableCell>{new Date(m.joined_at).toLocaleDateString()}</TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="subscription" className="mt-4">
          <div className="grid gap-4 md:grid-cols-2">
            <Card>
              <CardHeader><CardTitle>Current Plan</CardTitle></CardHeader>
              <CardContent>
                {ws.subscription ? (
                  <div className="space-y-2 text-sm">
                    <div><span className="text-muted-foreground">Plan:</span> <span className="font-medium">{ws.subscription.plan_name ?? 'Unknown'}</span></div>
                    <div><span className="text-muted-foreground">Status:</span> <Badge variant={ws.subscription.status === 'active' ? 'default' : 'secondary'}>{ws.subscription.status}</Badge></div>
                    <div><span className="text-muted-foreground">Users:</span> {ws.subscription.user_count}</div>
                    <div><span className="text-muted-foreground">Price/User:</span> {formatCents(ws.subscription.price_per_user_cents)}/mo</div>
                    {ws.subscription.stripe_customer_id && (
                      <div>
                        <span className="text-muted-foreground">Stripe:</span>{' '}
                        <a href={`https://dashboard.stripe.com/customers/${ws.subscription.stripe_customer_id}`} target="_blank" rel="noopener noreferrer" className="text-status-info-text hover:underline inline-flex items-center gap-1">
                          {ws.subscription.stripe_customer_id.slice(0, 20)}... <ExternalLink className="h-3 w-3" />
                        </a>
                      </div>
                    )}
                    {ws.subscription.manual_override && <Badge variant="outline">Manual Override</Badge>}
                  </div>
                ) : (
                  <p className="text-sm text-muted-foreground">No active subscription.</p>
                )}
              </CardContent>
            </Card>
            <Card>
              <CardHeader><CardTitle>Override Plan</CardTitle></CardHeader>
              <CardContent>
                <div className="space-y-3">
                  <div className="space-y-1">
                    <Label className="text-sm text-muted-foreground">Plan</Label>
                    <Select value={selectedPlanId} onValueChange={setSelectedPlanId}>
                      <SelectTrigger><SelectValue placeholder="Select a plan..." /></SelectTrigger>
                      <SelectContent>
                        {(plansQ.data || []).map((plan: any) => (
                          <SelectItem key={plan.id} value={plan.id}>{plan.name} ({formatCents(plan.price_per_user_cents)}/user)</SelectItem>
                        ))}
                      </SelectContent>
                    </Select>
                  </div>
                  <div className="space-y-1">
                    <Label className="text-sm text-muted-foreground">Allowed Members (blank = plan default)</Label>
                    <Input
                      type="number"
                      min={1}
                      placeholder={`Current: ${ws.subscription?.user_count ?? '—'}`}
                      value={memberLimit}
                      onChange={(e) => setMemberLimit(e.target.value)}
                    />
                  </div>
                  <Button
                    onClick={() => selectedPlanId && overridePlanMut.mutate({
                      planId: selectedPlanId,
                      userCount: memberLimit ? parseInt(memberLimit, 10) : undefined,
                    })}
                    disabled={!selectedPlanId || overridePlanMut.isPending}
                    className="w-full"
                  >
                    Override Plan
                  </Button>
                </div>
              </CardContent>
            </Card>
          </div>
        </TabsContent>

        <TabsContent value="integrations" className="mt-4">
          <div className="grid gap-4 md:grid-cols-3">
            {(ws.integrations || []).length === 0 ? (
              <p className="text-sm text-muted-foreground col-span-3">No integrations connected.</p>
            ) : (
              (ws.integrations || []).map((integ) => (
                <Card key={integ.id}>
                  <CardContent className="p-4">
                    <div className="flex items-center justify-between mb-2">
                      <span className="font-medium capitalize">{integ.platform}</span>
                      <Badge variant={integ.status === 'active' ? 'default' : integ.status === 'error' ? 'destructive' : 'secondary'}>{integ.status}</Badge>
                    </div>
                    <p className="text-xs text-muted-foreground">Connected by: {integ.connected_by ?? 'Unknown'}</p>
                    <p className="text-xs text-muted-foreground">Date: {new Date(integ.connected_at).toLocaleDateString()}</p>
                  </CardContent>
                </Card>
              ))
            )}
          </div>
        </TabsContent>

        <TabsContent value="ai-usage" className="mt-4">
          <div className="grid gap-4 md:grid-cols-3 mb-6">
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Tokens This Month</p><p className="text-2xl font-bold">{(ws.ai_usage?.tokens_this_month ?? 0).toLocaleString()}</p></CardContent></Card>
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Cost This Month</p><p className="text-2xl font-bold">{formatCents(ws.ai_usage?.cost_cents_this_month ?? 0)}</p></CardContent></Card>
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Requests This Month</p><p className="text-2xl font-bold">{ws.ai_usage?.requests_this_month ?? 0}</p></CardContent></Card>
          </div>
        </TabsContent>

        <TabsContent value="billing" className="mt-4">
          <Card>
            <CardHeader><CardTitle>Recent Invoices</CardTitle></CardHeader>
            <CardContent>
              {(ws.recent_invoices || []).length === 0 ? (
                <p className="text-sm text-muted-foreground">No invoices found.</p>
              ) : (
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Date</TableHead>
                      <TableHead>Amount</TableHead>
                      <TableHead>Status</TableHead>
                      <TableHead>Period</TableHead>
                      <TableHead>Link</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {(ws.recent_invoices || []).map((inv) => (
                      <TableRow key={inv.id}>
                        <TableCell>{new Date(inv.created_at).toLocaleDateString()}</TableCell>
                        <TableCell>{formatCents(inv.amount_cents)}</TableCell>
                        <TableCell><Badge variant={inv.status === 'paid' ? 'default' : 'secondary'}>{inv.status ?? 'unknown'}</Badge></TableCell>
                        <TableCell>{inv.period_start ? `${new Date(inv.period_start).toLocaleDateString()} - ${new Date(inv.period_end!).toLocaleDateString()}` : '--'}</TableCell>
                        <TableCell>{inv.invoice_url ? <a href={inv.invoice_url} target="_blank" rel="noopener noreferrer" className="text-status-info-text hover:underline inline-flex items-center gap-1">View <ExternalLink className="h-3 w-3" /></a> : '--'}</TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              )}
            </CardContent>
          </Card>
        </TabsContent>
      </Tabs>
    </div>
  )
}
