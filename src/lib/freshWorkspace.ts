import type { Workspace } from '@/types'

// The current workspace is kept in the browser between visits, so its logo
// link, plan and settings can be out of date. The fresh copy from the
// workspace list replaces it, but only when something changed, so pages that
// react to the current workspace do not reset on every refetch.
export function freshCurrentWorkspace(current: Workspace | null, fetched: Workspace[]): Workspace | null {
  if (!current) return null
  const fresh = fetched.find((workspace) => workspace.id === current.id)
  if (!fresh || JSON.stringify(fresh) === JSON.stringify(current)) return null
  return fresh
}
