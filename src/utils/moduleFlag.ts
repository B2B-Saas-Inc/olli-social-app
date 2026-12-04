import type { ModuleFlags } from '@/types'

export type RouteFlagState = 'loading' | 'on' | 'off'

interface PlanFlags {
  flags: ModuleFlags | null
  plan: string | null
  isLoading: boolean
}

export function readModuleFlag(flag: string, { flags, plan, isLoading }: PlanFlags): boolean {
  // While loading, or with no flags afterwards: paid plans get access
  if (isLoading || !flags) return plan != null && plan !== 'free'

  return (flags as unknown as Record<string, boolean>)[flag] ?? false
}

interface RouteFlagInput {
  workspaceSlug: string
  workspacesLoading: boolean
  hasWorkspaces: boolean
  featuresFetched: boolean
  enabled: boolean
}

export function routeFlagState({
  workspaceSlug,
  workspacesLoading,
  hasWorkspaces,
  featuresFetched,
  enabled,
}: RouteFlagInput): RouteFlagState {
  // Without a slug the plan query has not run. A workspace is still coming
  // unless the list has loaded and is empty.
  if (!workspaceSlug) return workspacesLoading || hasWorkspaces ? 'loading' : 'off'
  if (!featuresFetched) return 'loading'
  return enabled ? 'on' : 'off'
}
