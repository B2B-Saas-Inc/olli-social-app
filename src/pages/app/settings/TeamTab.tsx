import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { UserPlus, Trash2, Plus, X, Users } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { workspacesApi } from '@/api/workspaces'
import { teamsApi } from '@/api/teams'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Badge } from '@/components/ui/badge'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { formatDate, getInitials } from '@/lib/utils'
import type { Team, CreateTeamInput } from '@/types'

const inviteSchema = z.object({
  email: z.string().email('Please enter a valid email'),
  role: z.string().min(1, 'Please select a role'),
})
type InviteForm = z.infer<typeof inviteSchema>

interface MetadataEntry { key: string; value: string }

function metadataToEntries(metadata?: Record<string, string>): MetadataEntry[] {
  if (!metadata) return []
  return Object.entries(metadata).map(([key, value]) => ({ key, value }))
}
function entriesToMetadata(entries: MetadataEntry[]): Record<string, string> {
  return entries.reduce<Record<string, string>>((acc, { key, value }) => {
    if (key.trim()) acc[key.trim()] = value
    return acc
  }, {})
}

export function TeamTab() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  // Members state
  const [inviteOpen, setInviteOpen] = useState(false)
  const [removeId, setRemoveId] = useState<string | null>(null)

  // Teams state
  const [teamDialogOpen, setTeamDialogOpen] = useState(false)
  const [editTeam, setEditTeam] = useState<Team | null>(null)
  const [deleteTeamId, setDeleteTeamId] = useState<string | null>(null)
  const [teamName, setTeamName] = useState('')
  const [teamDesc, setTeamDesc] = useState('')
  const [teamMetadata, setTeamMetadata] = useState<MetadataEntry[]>([])

  const membersQuery = useQuery({
    queryKey: ['memberships', workspaceId],
    queryFn: () => workspacesApi.listMemberships(workspaceId),
    enabled: !!workspaceId,
  })

  const invitationsQuery = useQuery({
    queryKey: ['invitations', workspaceId],
    queryFn: () => workspacesApi.listInvitations(workspaceId),
    enabled: !!workspaceId,
  })

  const teamsQuery = useQuery({
    queryKey: ['teams', workspaceId],
    queryFn: () => teamsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const form = useForm<InviteForm>({
    resolver: zodResolver(inviteSchema),
    defaultValues: { role: 'member' },
  })

  const inviteMutation = useMutation({
    mutationFn: (data: InviteForm) => workspacesApi.createInvitation(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['invitations', workspaceId] })
      toast.success('Invitation sent!')
      setInviteOpen(false)
      form.reset()
    },
    onError: () => toast.error('Failed to send invitation'),
  })

  const removeMutation = useMutation({
    mutationFn: (id: string) => workspacesApi.removeMembership(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['memberships', workspaceId] })
      toast.success('Member removed')
      setRemoveId(null)
    },
  })

  const updateRoleMutation = useMutation({
    mutationFn: ({ id, role }: { id: string; role: string }) => workspacesApi.updateMembership(workspaceId, id, role),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['memberships', workspaceId] })
      toast.success('Role updated')
    },
  })

  const createTeamMutation = useMutation({
    mutationFn: (data: CreateTeamInput) => teamsApi.create(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Team created!')
      closeTeamDialog()
    },
    onError: () => toast.error('Failed to create team'),
  })

  const updateTeamMutation = useMutation({
    mutationFn: ({ id, data }: { id: string; data: Partial<CreateTeamInput> }) =>
      teamsApi.update(workspaceId, id, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Team updated!')
      closeTeamDialog()
    },
    onError: () => toast.error('Failed to update team'),
  })

  const deleteTeamMutation = useMutation({
    mutationFn: (id: string) => teamsApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Team deleted')
      setDeleteTeamId(null)
    },
  })

  const openCreateTeam = () => {
    setEditTeam(null)
    setTeamName('')
    setTeamDesc('')
    setTeamMetadata([])
    setTeamDialogOpen(true)
  }

  const openEditTeam = (team: Team) => {
    setEditTeam(team)
    setTeamName(team.name)
    setTeamDesc(team.description || '')
    setTeamMetadata(metadataToEntries(team.metadata))
    setTeamDialogOpen(true)
  }

  const closeTeamDialog = () => {
    setTeamDialogOpen(false)
    setEditTeam(null)
  }

  const handleTeamSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    if (!teamName.trim()) return
    const data: CreateTeamInput = {
      name: teamName.trim(),
      description: teamDesc.trim() || undefined,
      metadata: entriesToMetadata(teamMetadata),
    }
    if (editTeam) {
      updateTeamMutation.mutate({ id: editTeam.id, data })
    } else {
      createTeamMutation.mutate(data)
    }
  }

  const addMetaEntry = () => setTeamMetadata((prev) => [...prev, { key: '', value: '' }])
  const removeMetaEntry = (i: number) => setTeamMetadata((prev) => prev.filter((_, idx) => idx !== i))
  const updateMetaEntry = (i: number, field: 'key' | 'value', val: string) =>
    setTeamMetadata((prev) => prev.map((e, idx) => (idx === i ? { ...e, [field]: val } : e)))

  const members = membersQuery.data || []
  const invitations = invitationsQuery.data || []
  const teams = teamsQuery.data || []

  if (membersQuery.isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-6">
      <Tabs defaultValue="members">
        <TabsList>
          <TabsTrigger value="members">Members</TabsTrigger>
          <TabsTrigger value="teams">Teams</TabsTrigger>
        </TabsList>

        {/* Members Tab */}
        <TabsContent value="members" className="space-y-6 mt-4">
          <Card>
            <CardHeader className="flex flex-row items-center justify-between">
              <CardTitle>Team Members</CardTitle>
              <Button onClick={() => setInviteOpen(true)}>
                <UserPlus className="mr-2 h-4 w-4" /> Invite Member
              </Button>
            </CardHeader>
            <CardContent>
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Member</TableHead>
                    <TableHead>Role</TableHead>
                    <TableHead>Joined</TableHead>
                    <TableHead></TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {members.map((member) => (
                    <TableRow key={member.id}>
                      <TableCell>
                        <div className="flex items-center gap-3">
                          <Avatar className="h-8 w-8">
                            <AvatarImage src={member.user?.photo_url || undefined} />
                            <AvatarFallback className="text-xs">{getInitials(member.user?.display_name || member.user?.email)}</AvatarFallback>
                          </Avatar>
                          <div>
                            <p className="text-sm font-medium">{member.user?.display_name || 'User'}</p>
                            <p className="text-xs text-muted-foreground">{member.user?.email}</p>
                          </div>
                        </div>
                      </TableCell>
                      <TableCell>
                        {member.role === 'owner' ? (
                          <Badge>Owner</Badge>
                        ) : (
                          <Select
                            value={member.role}
                            onValueChange={(role) => updateRoleMutation.mutate({ id: member.id, role })}
                          >
                            <SelectTrigger className="w-28 h-8">
                              <SelectValue />
                            </SelectTrigger>
                            <SelectContent>
                              <SelectItem value="admin">Admin</SelectItem>
                              <SelectItem value="member">Member</SelectItem>
                            </SelectContent>
                          </Select>
                        )}
                      </TableCell>
                      <TableCell className="text-sm text-muted-foreground">{formatDate(member.joined_at || member.created_at)}</TableCell>
                      <TableCell>
                        {member.role !== 'owner' && (
                          <Button
                            variant="ghost"
                            size="icon"
                            className="h-8 w-8 hover:text-destructive"
                            onClick={() => setRemoveId(member.id)}
                          >
                            <Trash2 className="h-4 w-4" />
                          </Button>
                        )}
                      </TableCell>
                    </TableRow>
                  ))}
                </TableBody>
              </Table>
            </CardContent>
          </Card>

          {invitations.filter((inv) => !inv.accepted_at && !inv.expired).length > 0 && (
            <Card>
              <CardHeader>
                <CardTitle>Pending Invitations</CardTitle>
              </CardHeader>
              <CardContent>
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Email</TableHead>
                      <TableHead>Role</TableHead>
                      <TableHead>Invited by</TableHead>
                      <TableHead>Expires</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {invitations.filter((inv) => !inv.accepted_at && !inv.expired).map((inv) => (
                      <TableRow key={inv.id}>
                        <TableCell className="text-sm">{inv.email}</TableCell>
                        <TableCell><Badge variant="secondary">{inv.role}</Badge></TableCell>
                        <TableCell className="text-sm text-muted-foreground">{inv.inviter_name || '--'}</TableCell>
                        <TableCell className="text-sm text-muted-foreground">{formatDate(inv.expires_at)}</TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              </CardContent>
            </Card>
          )}
        </TabsContent>

        {/* Teams Tab */}
        <TabsContent value="teams" className="mt-4">
          <div className="space-y-4">
            <div className="flex items-center justify-between">
              <div>
                <h3 className="text-base font-semibold">Teams</h3>
                <p className="text-sm text-muted-foreground">Organize members into focused teams.</p>
              </div>
              <Button onClick={openCreateTeam}>
                <Plus className="mr-2 h-4 w-4" /> New Team
              </Button>
            </div>
            {teamsQuery.isLoading ? (
              <LoadingSpinner />
            ) : teams.length === 0 ? (
              <Card>
                <CardContent className="flex flex-col items-center justify-center py-10 text-center">
                  <Users className="h-10 w-10 text-muted-foreground mb-3" />
                  <p className="text-muted-foreground">No teams yet.</p>
                  <Button variant="outline" size="sm" className="mt-3" onClick={openCreateTeam}>Create Team</Button>
                </CardContent>
              </Card>
            ) : (
              <div className="grid gap-3 sm:grid-cols-2">
                {teams.map((team) => (
                  <Card key={team.id}>
                    <CardContent className="p-4">
                      <div className="flex items-start justify-between gap-2">
                        <div className="min-w-0">
                          <p className="font-medium">{team.name}</p>
                          {team.description && (
                            <p className="text-sm text-muted-foreground mt-0.5 line-clamp-2">{team.description}</p>
                          )}
                          <p className="text-xs text-muted-foreground mt-1">{team.member_count} members</p>
                          {team.metadata && Object.keys(team.metadata).length > 0 && (
                            <div className="flex flex-wrap gap-1 mt-2">
                              {Object.entries(team.metadata).map(([key, value]) => (
                                <Badge key={key} variant="outline" className="text-xs">
                                  {key}: {value}
                                </Badge>
                              ))}
                            </div>
                          )}
                        </div>
                        <div className="flex gap-1 shrink-0">
                          <Button variant="ghost" size="sm" onClick={() => openEditTeam(team)}>Edit</Button>
                          <Button
                            variant="ghost"
                            size="icon"
                            className="h-8 w-8 hover:text-destructive"
                            onClick={() => setDeleteTeamId(team.id)}
                          >
                            <Trash2 className="h-4 w-4" />
                          </Button>
                        </div>
                      </div>
                    </CardContent>
                  </Card>
                ))}
              </div>
            )}
          </div>
        </TabsContent>
      </Tabs>

      {/* Invite Member Dialog */}
      <Dialog open={inviteOpen} onOpenChange={setInviteOpen}>
        <DialogContent>
          <DialogHeader><DialogTitle>Invite Team Member</DialogTitle></DialogHeader>
          <form onSubmit={form.handleSubmit((d) => inviteMutation.mutate(d))} className="space-y-4">
            <div className="space-y-2">
              <Label>Email</Label>
              <Input placeholder="colleague@company.com" {...form.register('email')} />
              {form.formState.errors.email && <p className="text-sm text-destructive">{form.formState.errors.email.message}</p>}
            </div>
            <div className="space-y-2">
              <Label>Role</Label>
              <Select defaultValue="member" onValueChange={(v) => form.setValue('role', v)}>
                <SelectTrigger><SelectValue /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="admin">Admin</SelectItem>
                  <SelectItem value="member">Member</SelectItem>
                </SelectContent>
              </Select>
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setInviteOpen(false)}>Cancel</Button>
              <Button type="submit" disabled={inviteMutation.isPending}>
                {inviteMutation.isPending ? 'Sending...' : 'Send Invitation'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      {/* Create/Edit Team Dialog */}
      <Dialog open={teamDialogOpen} onOpenChange={closeTeamDialog}>
        <DialogContent className="sm:max-w-lg">
          <DialogHeader>
            <DialogTitle>{editTeam ? 'Edit Team' : 'New Team'}</DialogTitle>
          </DialogHeader>
          <form onSubmit={handleTeamSubmit} className="space-y-4">
            <div className="space-y-2">
              <Label>Name <span className="text-destructive">*</span></Label>
              <Input value={teamName} onChange={(e) => setTeamName(e.target.value)} placeholder="Team name" />
            </div>
            <div className="space-y-2">
              <Label>Description</Label>
              <Textarea value={teamDesc} onChange={(e) => setTeamDesc(e.target.value)} placeholder="What does this team focus on?" rows={2} />
            </div>
            <div className="space-y-2">
              <div className="flex items-center justify-between">
                <Label>Metadata</Label>
                <Button type="button" variant="ghost" size="sm" onClick={addMetaEntry}>
                  <Plus className="h-3 w-3 mr-1" /> Add Field
                </Button>
              </div>
              <div className="space-y-2">
                {teamMetadata.map((entry, i) => (
                  <div key={i} className="flex gap-2 items-center">
                    <Input
                      placeholder="Key"
                      value={entry.key}
                      onChange={(e) => updateMetaEntry(i, 'key', e.target.value)}
                      className="flex-1"
                    />
                    <Input
                      placeholder="Value"
                      value={entry.value}
                      onChange={(e) => updateMetaEntry(i, 'value', e.target.value)}
                      className="flex-1"
                    />
                    <Button type="button" variant="ghost" size="icon" className="h-8 w-8 shrink-0" onClick={() => removeMetaEntry(i)}>
                      <X className="h-4 w-4" />
                    </Button>
                  </div>
                ))}
              </div>
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={closeTeamDialog}>Cancel</Button>
              <Button
                type="submit"
                disabled={!teamName.trim() || createTeamMutation.isPending || updateTeamMutation.isPending}
              >
                {createTeamMutation.isPending || updateTeamMutation.isPending ? 'Saving...' : editTeam ? 'Update Team' : 'Create Team'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      <ConfirmDialog
        open={!!removeId}
        onOpenChange={() => setRemoveId(null)}
        title="Remove Member"
        description="Are you sure you want to remove this member from the workspace?"
        confirmLabel="Remove"
        onConfirm={() => removeId && removeMutation.mutate(removeId)}
        loading={removeMutation.isPending}
      />

      <ConfirmDialog
        open={!!deleteTeamId}
        onOpenChange={() => setDeleteTeamId(null)}
        title="Delete Team"
        description="Are you sure? Team members will not be removed from the workspace."
        confirmLabel="Delete"
        onConfirm={() => deleteTeamId && deleteTeamMutation.mutate(deleteTeamId)}
        loading={deleteTeamMutation.isPending}
      />
    </div>
  )
}
