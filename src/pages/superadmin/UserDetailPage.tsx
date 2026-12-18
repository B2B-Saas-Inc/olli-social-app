import { useState } from 'react'
import { useParams, useNavigate } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { apiErrorMessage } from '@/utils/apiError'
import { ArrowLeft, Ban, CheckCircle, ShieldAlert, Mail, Plus, Trash2 } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'

function formatCents(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`
}

const ROLES = ['admin', 'member', 'influencer', 'vip'] as const

export default function UserDetailPage() {
  const { id } = useParams<{ id: string }>()
  const navigate = useNavigate()
  const queryClient = useQueryClient()

  const [addWsId, setAddWsId] = useState('')
  const [addWsRole, setAddWsRole] = useState('member')

  const invalidateUser = () => queryClient.invalidateQueries({ queryKey: ['admin', 'user', id] })

  const { data: user, isLoading, isError, error } = useQuery({
    queryKey: ['admin', 'user', id],
    queryFn: () => adminApi.getUserDetail(id!),
    enabled: !!id,
  })

  const disableMut = useMutation({
    mutationFn: () => adminApi.disableUser(id!),
    onSuccess: () => { invalidateUser(); toast.success('User disabled') },
  })

  const enableMut = useMutation({
    mutationFn: () => adminApi.enableUser(id!),
    onSuccess: () => { invalidateUser(); toast.success('User enabled') },
  })

  const resetPwMut = useMutation({
    mutationFn: () => adminApi.resetUserPassword(id!),
    onSuccess: () => toast.success('Password reset email sent'),
  })

  const toggleSuperadminMut = useMutation({
    mutationFn: () => adminApi.toggleSuperadmin(id!),
    onSuccess: () => { invalidateUser(); toast.success('Superadmin status toggled') },
  })

  const addToWsMut = useMutation({
    mutationFn: ({ wsId, role }: { wsId: string; role: string }) =>
      adminApi.addUserToWorkspace(id!, wsId, role),
    onSuccess: () => { invalidateUser(); setAddWsId(''); toast.success('Added to workspace') },
    onError: (err) => toast.error(apiErrorMessage(err, 'Failed to add')),
  })

  const updateMembershipMut = useMutation({
    mutationFn: ({ wsId, data }: { wsId: string; data: { role?: string; status?: string } }) =>
      adminApi.updateUserMembership(id!, wsId, data),
    onSuccess: () => { invalidateUser(); toast.success('Membership updated') },
    onError: (err) => toast.error(apiErrorMessage(err, 'Failed to update')),
  })

  const removeMut = useMutation({
    mutationFn: (wsId: string) => adminApi.removeUserFromWorkspace(id!, wsId),
    onSuccess: () => { invalidateUser(); toast.success('Removed from workspace') },
    onError: (err) => toast.error(apiErrorMessage(err, 'Failed to remove')),
  })

  if (isLoading) {
    return <div className="flex items-center justify-center h-64"><p className="text-muted-foreground">Loading...</p></div>
  }

  if (isError || !user) {
    const status = (error as { response?: { status?: number } } | null)?.response?.status
    return (
      <div className="flex flex-col items-center justify-center h-64 gap-3">
        <p className="text-muted-foreground">{status === 404 ? 'User not found.' : 'Failed to load user.'}</p>
        <button onClick={() => navigate('/superadmin/users')} className="flex items-center gap-1 text-sm text-primary hover:underline">
          <ArrowLeft className="h-4 w-4" /> Back to Users
        </button>
      </div>
    )
  }

  return (
    <div>
      <button onClick={() => navigate('/superadmin/users')} className="flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground mb-4">
        <ArrowLeft className="h-4 w-4" /> Back to Users
      </button>

      <div className="flex items-start justify-between mb-6">
        <div className="flex items-center gap-4">
          {user.photo_url ? (
            <img src={user.photo_url} alt="" className="h-14 w-14 rounded-full" />
          ) : (
            <div className="flex h-14 w-14 items-center justify-center rounded-full bg-surface-skeleton text-xl font-bold text-text-secondary">
              {(user.display_name || user.email).charAt(0).toUpperCase()}
            </div>
          )}
          <div>
            <h1 className="text-2xl font-bold">{user.display_name || user.email.split('@')[0]}</h1>
            <p className="text-sm text-muted-foreground">{user.email}</p>
            <div className="flex gap-2 mt-1">
              {user.superadmin && <Badge variant="destructive">Superadmin</Badge>}
              {user.confirmed && <Badge variant="default">Confirmed</Badge>}
              {!user.confirmed && <Badge variant="secondary">Unconfirmed</Badge>}
              {user.disabled && <Badge variant="destructive">Disabled</Badge>}
            </div>
          </div>
        </div>
        <div className="flex gap-2">
          {user.disabled ? (
            <Button variant="outline" size="sm" onClick={() => enableMut.mutate()} disabled={enableMut.isPending}>
              <CheckCircle className="h-4 w-4 mr-1" /> Enable
            </Button>
          ) : (
            <Button variant="destructive" size="sm" onClick={() => disableMut.mutate()} disabled={disableMut.isPending}>
              <Ban className="h-4 w-4 mr-1" /> Disable
            </Button>
          )}
          <Button variant="outline" size="sm" onClick={() => resetPwMut.mutate()} disabled={resetPwMut.isPending}>
            <Mail className="h-4 w-4 mr-1" /> Reset Password
          </Button>
          <Button variant="outline" size="sm" onClick={() => toggleSuperadminMut.mutate()} disabled={toggleSuperadminMut.isPending}>
            <ShieldAlert className="h-4 w-4 mr-1" /> {user.superadmin ? 'Remove Superadmin' : 'Make Superadmin'}
          </Button>
        </div>
      </div>

      <Tabs defaultValue="overview">
        <TabsList>
          <TabsTrigger value="overview">Overview</TabsTrigger>
          <TabsTrigger value="workspaces">Workspaces ({user.memberships?.length ?? 0})</TabsTrigger>
          <TabsTrigger value="activity">Activity</TabsTrigger>
          <TabsTrigger value="ai-usage">AI Usage</TabsTrigger>
        </TabsList>

        <TabsContent value="overview" className="mt-4">
          <Card>
            <CardHeader><CardTitle>Profile Info</CardTitle></CardHeader>
            <CardContent>
              <div className="grid grid-cols-2 gap-4 text-sm">
                <div><span className="text-muted-foreground">Email:</span> {user.email}</div>
                <div><span className="text-muted-foreground">Display Name:</span> {user.display_name ?? 'Not set'}</div>
                <div><span className="text-muted-foreground">Created:</span> {new Date(user.created_at).toLocaleDateString()}</div>
                <div><span className="text-muted-foreground">Last Sign In:</span> {user.last_sign_in_at ? new Date(user.last_sign_in_at).toLocaleDateString() : 'Never'}</div>
                <div><span className="text-muted-foreground">Sign In Count:</span> {user.sign_in_count ?? 0}</div>
                <div><span className="text-muted-foreground">Confirmed:</span> {user.confirmed_at ? new Date(user.confirmed_at).toLocaleDateString() : 'No'}</div>
                <div><span className="text-muted-foreground">Disabled:</span> {user.disabled_at ? new Date(user.disabled_at).toLocaleDateString() : 'No'}</div>
                <div><span className="text-muted-foreground">Superadmin:</span> {user.superadmin ? 'Yes' : 'No'}</div>
              </div>
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="workspaces" className="mt-4 space-y-4">
          {/* Add to workspace */}
          <Card>
            <CardHeader className="pb-3"><CardTitle className="text-sm">Add to Workspace</CardTitle></CardHeader>
            <CardContent>
              <div className="flex gap-2">
                <Input
                  placeholder="Workspace ID or slug"
                  value={addWsId}
                  onChange={(e) => setAddWsId(e.target.value)}
                  className="flex-1"
                />
                <Select value={addWsRole} onValueChange={setAddWsRole}>
                  <SelectTrigger className="w-32"><SelectValue /></SelectTrigger>
                  <SelectContent>
                    {ROLES.map((r) => <SelectItem key={r} value={r} className="capitalize">{r}</SelectItem>)}
                  </SelectContent>
                </Select>
                <Button
                  onClick={() => addToWsMut.mutate({ wsId: addWsId.trim(), role: addWsRole })}
                  disabled={!addWsId.trim() || addToWsMut.isPending}
                  size="sm"
                >
                  <Plus className="h-4 w-4 mr-1" /> Add
                </Button>
              </div>
            </CardContent>
          </Card>

          {/* Memberships table */}
          <Card>
            <CardHeader><CardTitle>Memberships</CardTitle></CardHeader>
            <CardContent>
              {(user.memberships || []).length === 0 ? (
                <p className="text-sm text-muted-foreground">No workspace memberships.</p>
              ) : (
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Workspace</TableHead>
                      <TableHead>Role</TableHead>
                      <TableHead>Status</TableHead>
                      <TableHead>Joined</TableHead>
                      <TableHead></TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {(user.memberships || []).map((m) => (
                      <TableRow key={m.id}>
                        <TableCell>
                          <button
                            className="font-medium text-primary hover:underline"
                            onClick={() => navigate(`/superadmin/workspaces/${m.workspace_id}`)}
                          >
                            {m.workspace_name ?? m.workspace_slug}
                          </button>
                        </TableCell>
                        <TableCell>
                          <Select
                            value={m.role}
                            onValueChange={(role) => updateMembershipMut.mutate({ wsId: m.workspace_id, data: { role } })}
                          >
                            <SelectTrigger className="w-28 h-8">
                              <SelectValue />
                            </SelectTrigger>
                            <SelectContent>
                              {ROLES.map((r) => <SelectItem key={r} value={r} className="capitalize">{r}</SelectItem>)}
                            </SelectContent>
                          </Select>
                        </TableCell>
                        <TableCell>
                          <Select
                            value={m.status}
                            onValueChange={(status) => updateMembershipMut.mutate({ wsId: m.workspace_id, data: { status } })}
                          >
                            <SelectTrigger className={`w-24 h-8 ${m.status === 'active' ? '' : 'text-muted-foreground'}`}>
                              <SelectValue />
                            </SelectTrigger>
                            <SelectContent>
                              <SelectItem value="active">Active</SelectItem>
                              <SelectItem value="inactive">Inactive</SelectItem>
                              <SelectItem value="pending">Pending</SelectItem>
                            </SelectContent>
                          </Select>
                        </TableCell>
                        <TableCell className="text-sm text-muted-foreground">
                          {m.joined_at ? new Date(m.joined_at).toLocaleDateString() : '--'}
                        </TableCell>
                        <TableCell>
                          <Button
                            variant="ghost"
                            size="sm"
                            onClick={() => {
                              if (confirm(`Remove this user from ${m.workspace_name || 'this workspace'}?`))
                                removeMut.mutate(m.workspace_id)
                            }}
                            disabled={removeMut.isPending}
                          >
                            <Trash2 className="h-4 w-4 text-destructive" />
                          </Button>
                        </TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              )}
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="activity" className="mt-4">
          <Card>
            <CardHeader><CardTitle>Admin Audit Log</CardTitle></CardHeader>
            <CardContent>
              {(user.recent_activity || []).length === 0 ? (
                <p className="text-sm text-muted-foreground">No recent activity.</p>
              ) : (
                <div className="space-y-3">
                  {(user.recent_activity || []).map((log) => (
                    <div key={log.id} className="flex items-start justify-between border-b border-border pb-3 last:border-0">
                      <div>
                        <p className="text-sm font-medium">{log.action.replace(/_/g, ' ')}</p>
                        <p className="text-xs text-muted-foreground">{log.resource_type} {log.resource_id ? `#${String(log.resource_id).slice(0, 8)}` : ''}</p>
                      </div>
                      <span className="text-xs text-muted-foreground">{new Date(log.created_at).toLocaleDateString()}</span>
                    </div>
                  ))}
                </div>
              )}
            </CardContent>
          </Card>
        </TabsContent>

        <TabsContent value="ai-usage" className="mt-4">
          <div className="grid gap-4 md:grid-cols-3 mb-6">
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Tokens (30d)</p><p className="text-2xl font-bold">{(user.ai_usage_30d?.total_tokens ?? 0).toLocaleString()}</p></CardContent></Card>
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Cost (30d)</p><p className="text-2xl font-bold">{formatCents(user.ai_usage_30d?.total_cost_cents ?? 0)}</p></CardContent></Card>
            <Card><CardContent className="p-4"><p className="text-sm text-muted-foreground">Requests (30d)</p><p className="text-2xl font-bold">{user.ai_usage_30d?.total_requests ?? 0}</p></CardContent></Card>
          </div>
          <Card>
            <CardHeader><CardTitle>By Feature</CardTitle></CardHeader>
            <CardContent>
              {(user.ai_usage_30d?.by_feature || []).length === 0 ? (
                <p className="text-sm text-muted-foreground">No AI usage in the last 30 days.</p>
              ) : (
                <Table>
                  <TableHeader><TableRow><TableHead>Feature</TableHead><TableHead>Tokens</TableHead><TableHead>Cost</TableHead></TableRow></TableHeader>
                  <TableBody>
                    {(user.ai_usage_30d?.by_feature || []).map((f) => (
                      <TableRow key={f.feature}>
                        <TableCell className="font-medium capitalize">{f.feature}</TableCell>
                        <TableCell>{f.tokens.toLocaleString()}</TableCell>
                        <TableCell>{formatCents(f.cost_cents)}</TableCell>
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
