import { useParams } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/hooks/useAuth'
import { useAuthStore } from '@/stores/authStore'
import { apiClient, unwrapResource } from '@/api/client'
import { workspacesApi } from '@/api/workspaces'
import { useWorkspace } from '@/hooks/useWorkspace'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { formatDate, getInitials } from '@/lib/utils'
import { useState } from 'react'
import toast from 'react-hot-toast'
import type { User } from '@/types'

export default function ProfilePage() {
  const { userId } = useParams<{ userId: string }>()
  const currentUser = useAuthStore((s) => s.user)
  const { updateProfile, updateProfileLoading } = useAuth()
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const isOwnProfile = !userId || userId === currentUser?.id

  const [editMode, setEditMode] = useState(false)
  const [displayName, setDisplayName] = useState(currentUser?.display_name || '')
  const [jobTitle, setJobTitle] = useState(currentUser?.job_title || '')
  const [aiInstructions, setAiInstructions] = useState(currentUser?.ai_instructions || '')

  const otherUserQuery = useQuery({
    queryKey: ['user', userId],
    queryFn: async () => {
      const response = await apiClient.get(`/admin/users/${userId}`)
      return unwrapResource<User>(response.data.data)
    },
    enabled: !isOwnProfile && !!userId,
  })

  const myTeamsQuery = useQuery({
    queryKey: ['my-teams', workspaceId],
    queryFn: () => workspacesApi.myTeams(workspaceId),
    enabled: isOwnProfile && !!workspaceId,
  })

  const updateProfileMutation = useMutation({
    mutationFn: (data: { display_name?: string; job_title?: string; ai_instructions?: string }) =>
      apiClient.patch('/profile', { user: data }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['profile'] })
      toast.success('Profile updated!')
      setEditMode(false)
    },
    onError: () => toast.error('Failed to update profile'),
  })

  const user = isOwnProfile ? currentUser : otherUserQuery.data

  if (!isOwnProfile && otherUserQuery.isLoading) return <LoadingSpinner />

  return (
    <div className="max-w-2xl mx-auto space-y-6">
      <PageHeader title="Profile" />

      <Card>
        <CardContent className="p-8">
          <div className="flex items-center gap-6 mb-8">
            <Avatar className="h-20 w-20">
              <AvatarImage src={user?.photo_url || undefined} />
              <AvatarFallback className="text-2xl">{getInitials(user?.display_name || user?.email)}</AvatarFallback>
            </Avatar>
            <div>
              <h2 className="text-xl font-bold">{user?.display_name || user?.full_name || 'User'}</h2>
              <p className="text-sm text-muted-foreground">{user?.email}</p>
              {user?.job_title && <p className="text-sm text-muted-foreground mt-0.5">{user.job_title}</p>}
              <div className="flex gap-2 mt-2">
                {user?.superadmin && <Badge>Super Admin</Badge>}
                {user?.confirmed && <Badge variant="secondary">Verified</Badge>}
              </div>
            </div>
          </div>

          {isOwnProfile && (
            <>
              {editMode ? (
                <div className="space-y-4">
                  <div className="space-y-2">
                    <Label>Display Name</Label>
                    <Input
                      value={displayName}
                      onChange={(e) => setDisplayName(e.target.value)}
                      placeholder="Your display name"
                    />
                  </div>
                  <div className="space-y-2">
                    <Label>Job Title</Label>
                    <Input
                      value={jobTitle}
                      onChange={(e) => setJobTitle(e.target.value)}
                      placeholder="e.g. Head of Marketing"
                    />
                  </div>
                  <div className="space-y-2">
                    <Label>Personal AI Instructions</Label>
                    <Textarea
                      value={aiInstructions}
                      onChange={(e) => setAiInstructions(e.target.value)}
                      placeholder="Personal preferences for AI content generation..."
                      rows={3}
                    />
                    <p className="text-xs text-muted-foreground">
                      These instructions are applied on top of your workspace AI settings when generating content.
                    </p>
                  </div>
                  <div className="flex gap-2">
                    <Button
                      onClick={() => {
                        updateProfile({ display_name: displayName })
                        updateProfileMutation.mutate({ job_title: jobTitle, ai_instructions: aiInstructions })
                      }}
                      disabled={updateProfileLoading || updateProfileMutation.isPending}
                    >
                      {updateProfileLoading || updateProfileMutation.isPending ? 'Saving...' : 'Save'}
                    </Button>
                    <Button variant="outline" onClick={() => setEditMode(false)}>Cancel</Button>
                  </div>
                </div>
              ) : (
                <Button variant="outline" onClick={() => setEditMode(true)}>Edit Profile</Button>
              )}
            </>
          )}

          <div className="mt-6 pt-6 border-t space-y-3">
            <div>
              <p className="text-sm text-muted-foreground">Email</p>
              <p className="text-sm font-medium">{user?.email}</p>
            </div>
            <div>
              <p className="text-sm text-muted-foreground">Member since</p>
              <p className="text-sm font-medium">{formatDate(user?.created_at)}</p>
            </div>
          </div>
        </CardContent>
      </Card>

      {isOwnProfile && (
        <Card>
          <CardHeader>
            <CardTitle>My Teams</CardTitle>
          </CardHeader>
          <CardContent>
            {myTeamsQuery.isLoading ? (
              <LoadingSpinner size="sm" />
            ) : !myTeamsQuery.data?.length ? (
              <p className="text-sm text-muted-foreground">You are not a member of any teams in this workspace.</p>
            ) : (
              <div className="grid gap-3 sm:grid-cols-2">
                {myTeamsQuery.data.map((team) => (
                  <div key={team.id} className="rounded-lg border p-3">
                    <p className="font-medium text-sm">{team.name}</p>
                    {team.description && (
                      <p className="text-xs text-muted-foreground mt-0.5">{team.description}</p>
                    )}
                    <p className="text-xs text-muted-foreground mt-1">{team.member_count} members</p>
                  </div>
                ))}
              </div>
            )}
          </CardContent>
        </Card>
      )}
    </div>
  )
}
