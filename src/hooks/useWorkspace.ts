import { useEffect } from 'react'
import { useParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { workspacesApi } from '@/api/workspaces'
import { setWorkspaceGroup } from '@/lib/posthog'

export function useWorkspace() {
  const { workspaceSlug } = useParams<{ workspaceSlug: string }>()
  const { currentWorkspace, workspaces, setCurrentWorkspace, setWorkspaces } = useWorkspaceStore()

  const workspacesQuery = useQuery({
    queryKey: ['workspaces'],
    queryFn: () => workspacesApi.list(),
    staleTime: 1000 * 60 * 5,
  })

  // Sync workspace list to store
  useEffect(() => {
    if (workspacesQuery.data?.workspaces) {
      setWorkspaces(workspacesQuery.data.workspaces)
    }
  }, [workspacesQuery.data, setWorkspaces])

  // Set current workspace from URL slug
  useEffect(() => {
    if (workspaceSlug && workspaces.length > 0) {
      const ws = workspaces.find((w) => w.slug === workspaceSlug)
      if (ws && ws.id !== currentWorkspace?.id) {
        setCurrentWorkspace(ws)
        // Set PostHog workspace group
        setWorkspaceGroup(ws.id, ws.name, ws.current_plan_name)
      }
    }
  }, [workspaceSlug, workspaces, currentWorkspace?.id, setCurrentWorkspace])

  // Once workspaces are loaded, resolve strictly against the URL slug.
  // If the slug doesn't match any workspace the user has access to, return
  // null so callers (AppLayout) can redirect rather than silently rendering
  // stale store state for an arbitrary/guessed slug.
  const resolvedWorkspace = workspacesQuery.isLoading
    ? currentWorkspace
    : workspaceSlug
      ? (workspaces.find((w) => w.slug === workspaceSlug) ?? null)
      : currentWorkspace

  return {
    workspace: resolvedWorkspace,
    workspaceId: resolvedWorkspace?.id || '',
    workspaceSlug: resolvedWorkspace?.slug || workspaceSlug || '',
    workspaces,
    isLoading: workspacesQuery.isLoading,
    error: workspacesQuery.error,
    refetch: workspacesQuery.refetch,
  }
}
