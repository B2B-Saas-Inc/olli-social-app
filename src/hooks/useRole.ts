import { useQuery } from '@tanstack/react-query'
import { useWorkspace } from './useWorkspace'
import { workspacesApi } from '@/api/workspaces'
import { useAuthStore } from '@/stores/authStore'

type WorkspaceRole = 'owner' | 'admin' | 'member' | 'influencer' | 'vip'

export function useRole() {
  const { workspaceId } = useWorkspace()
  const user = useAuthStore((s) => s.user)

  const { data: memberships, isLoading } = useQuery({
    queryKey: ['memberships', workspaceId],
    queryFn: () => workspacesApi.listMemberships(workspaceId),
    enabled: !!workspaceId,
    staleTime: 1000 * 60 * 5,
  })

  const currentMembership = memberships?.find((m) => m.user?.id === user?.id)
  const currentRole: WorkspaceRole = (currentMembership?.role as WorkspaceRole) || 'member'

  return {
    currentRole,
    isAdmin: currentRole === 'admin' || currentRole === 'owner',
    isMember: currentRole === 'member',
    isInfluencer: currentRole === 'influencer',
    isVip: currentRole === 'vip',
    isOwner: currentRole === 'owner',
    isLoading,
    membership: currentMembership,
  }
}
