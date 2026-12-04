import { useQuery } from '@tanstack/react-query'
import { planFeaturesApi } from '@/api/planFeatures'
import { usePlanStore } from '@/stores/planStore'
import { useEffect } from 'react'
import { useWorkspace } from './useWorkspace'
import { readModuleFlag, routeFlagState, type RouteFlagState } from '@/utils/moduleFlag'
import type { PlanFeatures, PlanUsage } from '@/types'

export function usePlanFeatures(workspaceSlug: string) {
  const { setFeatures, setUsage, setPlan, setFlags, features, usage, plan, flags } = usePlanStore()

  const query = useQuery({
    queryKey: ['plan-features', workspaceSlug],
    queryFn: () => planFeaturesApi.getFeatures(workspaceSlug),
    enabled: !!workspaceSlug,
    staleTime: 1000 * 60 * 5, // 5 minutes
  })

  useEffect(() => {
    if (query.data) {
      setFeatures(query.data.features)
      setUsage(query.data.usage)
      setPlan(query.data.plan)
      if (query.data.flags) setFlags(query.data.flags)
    }
  }, [query.data, setFeatures, setUsage, setPlan, setFlags])

  return {
    features: query.data?.features || features,
    usage: query.data?.usage || usage,
    plan: query.data?.plan || plan,
    flags: query.data?.flags || flags,
    isLoading: query.isLoading,
    // Stays false while the query is disabled for want of a workspace slug
    isFetched: query.isFetched,
    error: query.error,
    refetch: query.refetch,
  }
}

// Client-side fallback feature-to-plan mapping
const FEATURE_PLAN_MAP: Record<string, string> = {
  ai_content_generation: 'team',
  avatar_chat: 'team',
  pixel_tracking: 'team',
  linkedin_messaging: 'team',
  api_access: 'team',
  advanced_analytics: 'team',
  bulk_operations: 'custom',
  custom_integrations: 'custom',
  priority_support: 'team',
}

const PLAN_HIERARCHY: Record<string, number> = {
  free: 0,
  team: 1,
  custom: 2,
}

export function useFeatureEnabled(workspaceSlug: string, feature: string): boolean {
  const { features, plan, isLoading } = usePlanFeatures(workspaceSlug)

  if (isLoading) return false

  // Check from server features if available
  if (features) {
    const featureValue = (features as Record<string, unknown>)[feature]
    if (typeof featureValue === 'boolean') return featureValue
    if (typeof featureValue === 'number') return featureValue > 0
    if (featureValue === null) return true // null = unlimited
  }

  // Client-side fallback
  const requiredPlan = FEATURE_PLAN_MAP[feature]
  if (!requiredPlan || !plan) return true // Unknown features default to enabled

  const currentLevel = PLAN_HIERARCHY[plan] ?? 0
  const requiredLevel = PLAN_HIERARCHY[requiredPlan] ?? 0
  return currentLevel >= requiredLevel
}

export function useWithinLimit(workspaceSlug: string, feature: string): boolean {
  const { features, usage, isLoading } = usePlanFeatures(workspaceSlug)

  if (isLoading) return true // Allow during loading

  if (!features || !usage) return true

  const limitMap: Record<string, { usageKey: keyof PlanUsage; limitKey: keyof PlanFeatures }> = {
    max_members: { usageKey: 'members', limitKey: 'max_members' },
    max_ai_tokens_per_month: { usageKey: 'ai_tokens_this_month', limitKey: 'max_ai_tokens_per_month' },
    max_campaigns: { usageKey: 'campaigns', limitKey: 'max_campaigns' },
  }

  const mapping = limitMap[feature]
  if (!mapping) return true

  const limit = features[mapping.limitKey]
  if (limit === null || limit === undefined) return true // null = unlimited

  const used = usage[mapping.usageKey]
  return (used as number) < (limit as number)
}

// Returns true if module flag is enabled.
// While loading: fail-open for paid plans, fail-closed for free/unknown plans.
// After loading: returns the flag value, defaulting to false for unknown flags.
// The special sentinel '__always_enabled__' always returns true (used for
// non-gated items that still flow through the same code path).
export function useModuleFlag(flag: string): boolean {
  if (flag === '__always_enabled__') return true

  const { workspaceSlug } = useWorkspace()
  const { flags, plan, isLoading } = usePlanFeatures(workspaceSlug)

  return readModuleFlag(flag, { flags, plan, isLoading })
}

// For routes, where reading "off" too early redirects away for good: answers
// 'loading' until the workspace and its plan features have resolved.
export function useRouteFlag(flag: string): RouteFlagState {
  const { workspaceSlug, hasWorkspaces, isLoading: workspacesLoading } = useWorkspace()
  const { flags, plan, isLoading, isFetched } = usePlanFeatures(workspaceSlug)

  return routeFlagState({
    workspaceSlug,
    workspacesLoading,
    hasWorkspaces,
    featuresFetched: isFetched,
    enabled: readModuleFlag(flag, { flags, plan, isLoading }),
  })
}
