import type { ModuleFlags } from '@/types'

export type RouteFlagState = 'loading' | 'on' | 'off'

// A module is on only when the server's flags say so, on any plan: nothing loaded,
// a failed request and an unknown flag all read as off.
export function readModuleFlag(flag: string, flags: ModuleFlags | null): boolean {
  return (flags as unknown as Record<string, boolean> | null)?.[flag] === true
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
