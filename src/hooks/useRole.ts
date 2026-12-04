import { useQuery } from '@tanstack/react-query'
import { useWorkspace } from './useWorkspace'
import { billingApi } from '@/api/billing'
import { workspacesApi } from '@/api/workspaces'
import { useAuthStore } from '@/stores/authStore'
import { isSubscriptionRequiredError } from '@/utils/subscription'
import type { WorkspaceMembership } from '@/types'

type WorkspaceRole = 'owner' | 'admin' | 'member' | 'influencer' | 'vip'

async function fetchOwnRole(
  workspaceId: string,
  userId: string | undefined
): Promise<{ role?: string; membership?: WorkspaceMembership }> {
  try {
    const memberships = await workspacesApi.listMemberships(workspaceId)
    const membership = memberships.find((m) => m.user?.id === userId)
    return { role: membership?.role, membership }
  } catch (error) {
    if (!isSubscriptionRequiredError(error)) throw error
    // A refused workspace still serves billing, which lists each active member's
    // role. Without it an admin would lose the way to pay.
    const billing = await billingApi.getBillingInfo(workspaceId)
    return { role: billing.team_usage.find((m) => m.user_id === userId)?.role }
  }
}

export function useRole() {
  const { workspaceId } = useWorkspace()
  const user = useAuthStore((s) => s.user)

  const { data, isLoading } = useQuery({
    queryKey: ['memberships', workspaceId, 'own-role', user?.id],
    queryFn: () => fetchOwnRole(workspaceId, user?.id),
    enabled: !!workspaceId,
    staleTime: 1000 * 60 * 5,
  })

  const currentRole: WorkspaceRole = (data?.role as WorkspaceRole) || 'member'

  return {
    currentRole,
    isAdmin: currentRole === 'admin' || currentRole === 'owner',
    isMember: currentRole === 'member',
    isInfluencer: currentRole === 'influencer',
    isVip: currentRole === 'vip',
    isOwner: currentRole === 'owner',
    isLoading,
    membership: data?.membership,
  }
}
