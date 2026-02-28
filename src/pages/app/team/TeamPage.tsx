import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { Users, Plus, UserPlus, Trash2 } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { teamsApi } from '@/api/teams'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import { getInitials } from '@/lib/utils'
import type { Team } from '@/types'

const createSchema = z.object({ name: z.string().min(1, 'Team name is required') })
type CreateForm = z.infer<typeof createSchema>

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

const teamDetailQuery = useQuery({
queryKey: ['team', workspaceId, selectedTeam?.id],
queryFn: () => teamsApi.get(workspaceId, selectedTeam!.id),
enabled: !!workspaceId && !!selectedTeam?.id,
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
                <Avatar key={member.id} className="h-8 w-8 border-2 border-white">  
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

  {/* Team Detail Dialog */}  
  <Dialog open={!!selectedTeam} onOpenChange={() => setSelectedTeam(null)}>  
    <DialogContent>  
      <DialogHeader><DialogTitle>{selectedTeam?.name}</DialogTitle></DialogHeader>  
      {teamDetailQuery.isLoading ? (  
        <LoadingSpinner size="sm" />  
      ) : (  
        <div className="space-y-3">  
          <p className="text-sm text-muted-foreground">{teamDetailQuery.data?.member_count || 0} members</p>  
          {(teamDetailQuery.data?.members || []).map((member) => (  
            <div key={member.id} className="flex items-center gap-3 rounded-lg border p-3">  
              <Avatar className="h-8 w-8">  
                <AvatarImage src={member.photo_url || undefined} />  
                <AvatarFallback className="text-xs">{getInitials(member.display_name || member.email)}</AvatarFallback>  
              </Avatar>  
              <div>  
                <p className="text-sm font-medium">{member.display_name || 'Unknown'}</p>  
                <p className="text-xs text-muted-foreground">{member.email}</p>  
              </div>  
            </div>  
          ))}  
        </div>  
      )}  
    </DialogContent>  
  </Dialog>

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

