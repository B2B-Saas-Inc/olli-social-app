import { useEffect } from 'react'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { billingApi } from '@/api/billing'
import { campaignsApi } from '@/api/campaigns'
import { useSubscriptionStore } from '@/stores/subscriptionStore'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { isSubscriptionRequiredError } from '@/utils/subscription'

// Payment is often fixed elsewhere (the Stripe portal, another admin, support),
// so a refused workspace is checked again on a timer and when the tab regains focus.
const RECHECK = { staleTime: 0, refetchOnWindowFocus: 'always', refetchInterval: 60_000 } as const

// Asks a route the subscription check covers. Billing status cannot answer this:
// a manual override reopens a workspace and leaves its status as it was.
async function isStillRefused(workspaceId: string): Promise<boolean> {
  try {
    await campaignsApi.list(workspaceId, { per_page: 1 })
    return false
  } catch (error) {
    if (isSubscriptionRequiredError(error)) return true
    // A role that may not list campaigns still got past the subscription check.
    if ((error as { response?: { status?: number } }).response?.status === 403) return false
    throw error
  }
}

function useBlockedSince(): number | undefined {
  const workspace = useWorkspaceStore((s) => s.currentWorkspace)
  return useSubscriptionStore((s) =>
    workspace ? (s.blockedSince[workspace.id] ?? s.blockedSince[workspace.slug]) : undefined
  )
}

// Whether the API has refused the selected workspace for its subscription.
export function useIsSubscriptionBlocked(): boolean {
  return useBlockedSince() !== undefined
}

// Loads the billing state that explains a refusal, and lifts the refusal once the
// API serves the workspace again. Mount once, in the app layout.
export function useSubscriptionBlock() {
  const workspace = useWorkspaceStore((s) => s.currentWorkspace)
  const blockedSince = useBlockedSince()
  const isBlocked = blockedSince !== undefined
  const queryClient = useQueryClient()

  const billingQuery = useQuery({
    queryKey: ['billing', workspace?.id],
    queryFn: () => billingApi.getBillingInfo(workspace!.id),
    enabled: isBlocked && !!workspace,
    ...RECHECK,
  })
  const status = billingQuery.data?.subscription_status

  // Keyed by refusal so an earlier answer is never reused, and by status so a
  // change in billing is checked at once.
  const recheckQuery = useQuery({
    queryKey: ['subscription-recheck', workspace?.id, blockedSince, status],
    queryFn: () => isStillRefused(workspace!.id),
    enabled: isBlocked && !!workspace && billingQuery.isFetched,
    ...RECHECK,
  })
  const isLifted = recheckQuery.data === false

  useEffect(() => {
    if (!isBlocked || !workspace || !isLifted) return

    useSubscriptionStore.getState().clearBlocked([workspace.id, workspace.slug])
    queryClient.invalidateQueries()
  }, [isBlocked, isLifted, workspace, queryClient])

  return { isBlocked, status, isLoadingStatus: billingQuery.isLoading }
}
