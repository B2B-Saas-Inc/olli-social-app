import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { UserPlus, Trash2, Plus, X, Users, RotateCw, Download } from 'lucide-react'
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
import { RequireAdmin } from '@/components/shared/RequireAdmin'
import { apiErrorMessage } from '@/utils/apiError'
import { ImportMembersDialog } from '@/components/settings/ImportMembersDialog'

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
  const [importOpen, setImportOpen] = useState(false)
  const [searchParams, setSearchParams] = useSearchParams()
  const googleImportId = searchParams.get('import') === 'google' ? searchParams.get('import_id') : null
  const importError = searchParams.get('import') === 'google' ? searchParams.get('import_error') : null

  // Back from Google sign-in: open the import on the directory it read, or say
  // why it could not be read.
  useEffect(() => {
    if (googleImportId) setImportOpen(true)
    if (importError) {
      toast.error(importError, { id: 'member-import-google' })
      setSearchParams({ tab: 'team' }, { replace: true })
    }
  }, [googleImportId, importError, setSearchParams])

  const closeImport = (open: boolean) => {
    setImportOpen(open)
    if (!open && googleImportId) setSearchParams({ tab: 'team' }, { replace: true })
  }
  const [removeId, setRemoveId] = useState<string | null>(null)

  // Teams state
  const [teamDialogOpen, setTeamDialogOpen] = useState(false)
  const [editTeam, setEditTeam] = useState<Team | null>(null)
  const [deleteTeamId, setDeleteTeamId] = useState<string | null>(null)
  const [teamName, setTeamName] = useState('')
  const [teamDesc, setTeamDesc] = useState('')
  const [teamMetadata, setTeamMetadata] = useState<MetadataEntry[]>([])

  // Team members management state
  const [membersTeam, setMembersTeam] = useState<Team | null>(null)
  const [addMemberUserId, setAddMemberUserId] = useState('')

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
    // The API says why, such as every seat being taken.
    onError: (error) => toast.error(apiErrorMessage(error, 'Failed to send invitation')),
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

  const resendInvitationMutation = useMutation({
    mutationFn: (id: string) => workspacesApi.resendInvitation(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['invitations', workspaceId] })
      toast.success('Invitation resent')
    },
    onError: () => toast.error('Failed to resend invitation'),
  })

  const deleteInvitationMutation = useMutation({
    mutationFn: (id: string) => workspacesApi.deleteInvitation(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['invitations', workspaceId] })
      toast.success('Invitation deleted')
    },
    onError: () => toast.error('Failed to delete invitation'),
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

  const teamMembershipsQuery = useQuery({
    queryKey: ['team-memberships', workspaceId, membersTeam?.id],
    queryFn: () => teamsApi.listMembers(workspaceId, membersTeam!.id),
    enabled: !!workspaceId && !!membersTeam,
  })

  const addTeamMemberMutation = useMutation({
    mutationFn: ({ teamId, userId }: { teamId: string; userId: string }) =>
      teamsApi.addMember(workspaceId, teamId, userId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['team-memberships', workspaceId, membersTeam?.id] })
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Member added to team')
      setAddMemberUserId('')
    },
    onError: () => toast.error('Failed to add member'),
  })

  const removeTeamMemberMutation = useMutation({
    mutationFn: ({ teamId, membershipId }: { teamId: string; membershipId: string }) =>
      teamsApi.removeMember(workspaceId, teamId, membershipId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['team-memberships', workspaceId, membersTeam?.id] })
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Member removed from team')
    },
    onError: () => toast.error('Failed to remove member'),
  })

  const members = membersQuery.data || []
  const invitations = invitationsQuery.data || []
  const teams = teamsQuery.data || []

  const teamMemberUserIds = new Set(
    (teamMembershipsQuery.data || []).map((m) => m.user?.id).filter(Boolean)
  )
  const availableMembers = members.filter((m) => m.user && !teamMemberUserIds.has(m.user.id))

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
            <CardHeader className="flex flex-row flex-wrap items-center justify-between gap-3 space-y-0">
              <CardTitle>Team Members</CardTitle>
              <RequireAdmin>
                <div className="flex flex-wrap gap-2">
                  <Button variant="outline" onClick={() => setImportOpen(true)}>
                    <Download className="mr-2 h-4 w-4" /> Import
                  </Button>
                  <Button onClick={() => setInviteOpen(true)}>
                    <UserPlus className="mr-2 h-4 w-4" /> Invite Member
                  </Button>
                </div>
              </RequireAdmin>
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
                      <TableHead></TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {invitations.filter((inv) => !inv.accepted_at && !inv.expired).map((inv) => (
                      <TableRow key={inv.id}>
                        <TableCell className="text-sm">{inv.email}</TableCell>
                        <TableCell><Badge variant="secondary">{inv.role}</Badge></TableCell>
                        <TableCell className="text-sm text-muted-foreground">{inv.inviter_name || '--'}</TableCell>
                        <TableCell className="text-sm text-muted-foreground">{formatDate(inv.expires_at)}</TableCell>
                        <TableCell>
                          <div className="flex gap-1">
                            <Button
                              variant="ghost"
                              size="icon"
                              className="h-8 w-8"
                              disabled={resendInvitationMutation.isPending}
                              onClick={() => resendInvitationMutation.mutate(inv.id)}
                              title="Resend invitation"
                            >
                              <RotateCw className="h-4 w-4" />
                            </Button>
                            <Button
                              variant="ghost"
                              size="icon"
                              className="h-8 w-8 hover:text-destructive"
                              disabled={deleteInvitationMutation.isPending}
                              onClick={() => deleteInvitationMutation.mutate(inv.id)}
                              title="Delete invitation"
                            >
                              <Trash2 className="h-4 w-4" />
                            </Button>
                          </div>
                        </TableCell>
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
              <RequireAdmin>
                <Button onClick={openCreateTeam}>
                  <Plus className="mr-2 h-4 w-4" /> New Team
                </Button>
              </RequireAdmin>
            </div>
            {teamsQuery.isLoading ? (
              <LoadingSpinner />
            ) : teams.length === 0 ? (
              <Card>
                <CardContent className="flex flex-col items-center justify-center py-10 text-center">
                  <Users className="h-10 w-10 text-muted-foreground mb-3" />
                  <p className="text-muted-foreground">No teams yet.</p>
                  <RequireAdmin>
                    <Button variant="outline" size="sm" className="mt-3" onClick={openCreateTeam}>Create Team</Button>
                  </RequireAdmin>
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
                          <p className="text-xs text-muted-foreground mt-1">{team.member_count} member{team.member_count !== 1 ? 's' : ''}</p>
                          {team.members && team.members.length > 0 && (
                            <div className="flex -space-x-2 mt-2">
                              {team.members.slice(0, 5).map((m) => (
                                <Avatar key={m.id} className="h-7 w-7 border-2 border-background">
                                  <AvatarImage src={m.photo_url || undefined} />
                                  <AvatarFallback className="text-[10px]">{getInitials(m.display_name || m.email)}</AvatarFallback>
                                </Avatar>
                              ))}
                              {team.members.length > 5 && (
                                <div className="h-7 w-7 rounded-full border-2 border-background bg-muted flex items-center justify-center">
                                  <span className="text-[10px] text-muted-foreground">+{team.members.length - 5}</span>
                                </div>
                              )}
                            </div>
                          )}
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
                          <Button variant="ghost" size="sm" onClick={() => setMembersTeam(team)}>
                            <Users className="mr-1 h-3 w-3" /> Members
                          </Button>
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

      <RequireAdmin>
        <ImportMembersDialog
          open={importOpen}
          onOpenChange={closeImport}
          workspaceId={workspaceId}
          googleImportId={googleImportId}
        />
      </RequireAdmin>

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

      {/* Manage Team Members Dialog */}
      {membersTeam && (
        <Dialog open onOpenChange={() => setMembersTeam(null)}>
          <DialogContent className="sm:max-w-lg">
            <DialogHeader>
              <DialogTitle>Manage Members — {membersTeam.name}</DialogTitle>
            </DialogHeader>
            <div className="space-y-4">
              {/* Add member */}
              <div className="space-y-2">
                <Label>Add workspace member</Label>
                <div className="flex gap-2">
                  {availableMembers.length === 0 ? (
                    <p className="text-sm text-muted-foreground py-1.5">All workspace members are in this team</p>
                  ) : (
                    <>
                      <Select value={addMemberUserId || undefined} onValueChange={setAddMemberUserId}>
                        <SelectTrigger className="flex-1">
                          <SelectValue placeholder="Select a member to add..." />
                        </SelectTrigger>
                        <SelectContent>
                          {availableMembers.map((m) => (
                            <SelectItem key={m.user!.id} value={m.user!.id}>
                              {m.user!.display_name || m.user!.email}
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                      <Button
                        disabled={!addMemberUserId || addTeamMemberMutation.isPending}
                        onClick={() => {
                          addTeamMemberMutation.mutate({ teamId: membersTeam.id, userId: addMemberUserId })
                        }}
                      >
                        <UserPlus className="mr-1 h-4 w-4" />
                        {addTeamMemberMutation.isPending ? 'Adding...' : 'Add'}
                      </Button>
                    </>
                  )}
                </div>
              </div>

              {/* Current members */}
              <div className="space-y-2">
                <Label>Current members</Label>
                {teamMembershipsQuery.isLoading ? (
                  <LoadingSpinner />
                ) : (teamMembershipsQuery.data || []).length === 0 ? (
                  <p className="text-sm text-muted-foreground py-3 text-center">No members yet</p>
                ) : (
                  <div className="border rounded-md divide-y max-h-64 overflow-y-auto">
                    {(teamMembershipsQuery.data || []).map((membership) => (
                      <div key={membership.id} className="flex items-center justify-between px-3 py-2">
                        <div className="flex items-center gap-3">
                          <Avatar className="h-8 w-8">
                            <AvatarImage src={membership.user?.photo_url || undefined} />
                            <AvatarFallback className="text-xs">
                              {getInitials(membership.user?.display_name || membership.user?.email)}
                            </AvatarFallback>
                          </Avatar>
                          <div>
                            <p className="text-sm font-medium">{membership.user?.display_name || 'User'}</p>
                            <p className="text-xs text-muted-foreground">{membership.user?.email}</p>
                          </div>
                        </div>
                        <Button
                          variant="ghost"
                          size="icon"
                          className="h-8 w-8 hover:text-destructive"
                          disabled={removeTeamMemberMutation.isPending}
                          onClick={() => {
                            removeTeamMemberMutation.mutate({ teamId: membersTeam.id, membershipId: membership.id })
                          }}
                        >
                          <Trash2 className="h-4 w-4" />
                        </Button>
                      </div>
                    ))}
                  </div>
                )}
              </div>
            </div>
            <DialogFooter>
              <Button variant="outline" onClick={() => setMembersTeam(null)}>Done</Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      )}
    </div>
  )
}
