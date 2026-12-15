import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { Users, Plus, UserPlus, Trash2, X } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { teamsApi } from '@/api/teams'
import { workspacesApi } from '@/api/workspaces'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import { getInitials } from '@/lib/utils'
import type { Team } from '@/types'

const createSchema = z.object({ name: z.string().min(1, 'Team name is required') })
type CreateForm = z.infer<typeof createSchema>

// ── Team Members Dialog ──

interface TeamMembersDialogProps {
  team: Team
  workspaceId: string
  open: boolean
  onClose: () => void
}

function TeamMembersDialog({ team, workspaceId, open, onClose }: TeamMembersDialogProps) {
  const queryClient = useQueryClient()
  const [addUserId, setAddUserId] = useState('')
  const [removeMembershipId, setRemoveMembershipId] = useState<string | null>(null)

  const membersQuery = useQuery({
    queryKey: ['team_memberships', workspaceId, team.id],
    queryFn: () => teamsApi.listMembers(workspaceId, team.id),
    enabled: open,
  })

  const workspaceMembersQuery = useQuery({
    queryKey: ['memberships', workspaceId],
    queryFn: () => workspacesApi.listMemberships(workspaceId),
    enabled: open,
  })

  const addMutation = useMutation({
    mutationFn: (userId: string) => teamsApi.addMember(workspaceId, team.id, userId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['team_memberships', workspaceId, team.id] })
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Member added!')
      setAddUserId('')
    },
    onError: () => toast.error('Failed to add member'),
  })

  const removeMutation = useMutation({
    mutationFn: (membershipId: string) => teamsApi.removeMember(workspaceId, team.id, membershipId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['team_memberships', workspaceId, team.id] })
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Member removed')
      setRemoveMembershipId(null)
    },
    onError: () => toast.error('Failed to remove member'),
  })

  const teamMembers = membersQuery.data || []
  const teamMemberUserIds = new Set(teamMembers.map((m) => m.user?.id).filter(Boolean))
  const availableMembers = (workspaceMembersQuery.data || []).filter(
    (m) => m.user?.id && !teamMemberUserIds.has(m.user.id)
  )

  return (
    <>
      <Dialog open={open} onOpenChange={onClose}>
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Members — {team.name}</DialogTitle>
          </DialogHeader>

          {membersQuery.isLoading ? (
            <LoadingSpinner />
          ) : (
            <div className="space-y-4">
              {availableMembers.length > 0 && (
                <div className="flex gap-2">
                  <Select value={addUserId} onValueChange={setAddUserId}>
                    <SelectTrigger className="flex-1">
                      <SelectValue placeholder="Add a workspace member..." />
                    </SelectTrigger>
                    <SelectContent>
                      {availableMembers.map((m) => (
                        <SelectItem key={m.id} value={m.user?.id || m.id}>
                          {m.user?.display_name || m.user?.email || 'Unknown'}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                  <Button
                    size="icon"
                    disabled={!addUserId || addMutation.isPending}
                    onClick={() => addUserId && addMutation.mutate(addUserId)}
                  >
                    <UserPlus className="h-4 w-4" />
                  </Button>
                </div>
              )}

              {teamMembers.length === 0 ? (
                <p className="text-sm text-muted-foreground text-center py-4">No members assigned yet.</p>
              ) : (
                <div className="space-y-2">
                  {teamMembers.map((membership) => (
                    <div key={membership.id} className="flex items-center justify-between">
                      <div className="flex items-center gap-2">
                        <Avatar className="h-7 w-7">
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
                        className="h-7 w-7 hover:text-destructive"
                        onClick={() => setRemoveMembershipId(membership.id)}
                      >
                        <X className="h-3.5 w-3.5" />
                      </Button>
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}
        </DialogContent>
      </Dialog>

      <ConfirmDialog
        open={!!removeMembershipId}
        onOpenChange={() => setRemoveMembershipId(null)}
        title="Remove Member"
        description="Remove this member from the team?"
        confirmLabel="Remove"
        onConfirm={() => removeMembershipId && removeMutation.mutate(removeMembershipId)}
        loading={removeMutation.isPending}
      />
    </>
  )
}

// ── Page ──

export default function TeamPage() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [createOpen, setCreateOpen] = useState(false)
  const [selectedTeam, setSelectedTeam] = useState<Team | null>(null)
  const [deleteId, setDeleteId] = useState<string | null>(null)

  const query = useQuery({
    queryKey: ['teams', workspaceId],
    queryFn: () => teamsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const form = useForm<CreateForm>({ resolver: zodResolver(createSchema) })

  const createMutation = useMutation({
    mutationFn: (data: CreateForm) => teamsApi.create(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Team created!')
      setCreateOpen(false)
      form.reset()
    },
    onError: () => toast.error('Failed to create team'),
  })

  const deleteMutation = useMutation({
    mutationFn: (id: string) => teamsApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['teams', workspaceId] })
      toast.success('Team deleted')
      setDeleteId(null)
    },
  })

  const teams = query.data || []

  return (
    <div>
      <PageHeader
        title="Teams"
        description="Organize your workspace members into teams"
        action={
          <Button onClick={() => setCreateOpen(true)}>
            <Plus className="mr-2 h-4 w-4" /> New Team
          </Button>
        }
      />

      {query.isLoading ? (
        <LoadingSpinner />
      ) : teams.length === 0 ? (
        <EmptyState
          icon={Users}
          title="No teams yet"
          description="Create teams to organize your workspace members."
          actionLabel="Create Team"
          onAction={() => setCreateOpen(true)}
        />
      ) : (
        <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
          {teams.map((team) => (
            <Card
              key={team.id}
              className="cursor-pointer hover:shadow-md transition-shadow"
              onClick={() => setSelectedTeam(team)}
            >
              <CardContent className="p-5">
                <div className="flex items-center justify-between mb-3">
                  <h3 className="font-semibold">{team.name}</h3>
                  <Badge variant="secondary">{team.member_count} members</Badge>
                </div>
                <div className="flex -space-x-2">
                  {(team.members || []).slice(0, 5).map((member) => (
                    <Avatar key={member.id} className="h-8 w-8 border-2 border-surface-raised">
                      <AvatarImage src={member.photo_url || undefined} />
                      <AvatarFallback className="text-xs">{getInitials(member.display_name || member.email)}</AvatarFallback>
                    </Avatar>
                  ))}
                </div>
                <Button
                  variant="ghost"
                  size="sm"
                  className="mt-3 text-destructive hover:text-destructive"
                  onClick={(e) => { e.stopPropagation(); setDeleteId(team.id) }}
                >
                  <Trash2 className="mr-1 h-3 w-3" /> Delete
                </Button>
              </CardContent>
            </Card>
          ))}
        </div>
      )}

      {/* Create Dialog */}
      <Dialog open={createOpen} onOpenChange={setCreateOpen}>
        <DialogContent>
          <DialogHeader><DialogTitle>Create Team</DialogTitle></DialogHeader>
          <form onSubmit={form.handleSubmit((d) => createMutation.mutate(d))} className="space-y-4">
            <div className="space-y-2">
              <Label>Team Name</Label>
              <Input placeholder="e.g. Marketing" {...form.register('name')} />
              {form.formState.errors.name && <p className="text-sm text-destructive">{form.formState.errors.name.message}</p>}
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setCreateOpen(false)}>Cancel</Button>
              <Button type="submit" disabled={createMutation.isPending}>
                {createMutation.isPending ? 'Creating...' : 'Create Team'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      {/* Team Members Dialog */}
      {selectedTeam && (
        <TeamMembersDialog
          team={selectedTeam}
          workspaceId={workspaceId}
          open={!!selectedTeam}
          onClose={() => setSelectedTeam(null)}
        />
      )}

      <ConfirmDialog
        open={!!deleteId}
        onOpenChange={() => setDeleteId(null)}
        title="Delete Team"
        description="Are you sure? Team members will not be removed from the workspace."
        confirmLabel="Delete"
        onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}
