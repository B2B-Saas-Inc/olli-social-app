import { useEffect } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { workspacesApi } from '@/api/workspaces'
import { setWorkspaceGroup } from '@/lib/posthog'
import { freshCurrentWorkspace } from '@/lib/freshWorkspace'

export function useWorkspace() {
  const { currentWorkspace, workspaces, setCurrentWorkspace, setWorkspaces } = useWorkspaceStore()

  const workspacesQuery = useQuery({
    queryKey: ['workspaces'],
    queryFn: () => workspacesApi.list(),
    staleTime: 1000 * 60 * 5,
  })

  // Sync workspace list to store, and the current workspace with its fresh
  // copy: the saved one can carry a logo link that no longer loads.
  useEffect(() => {
    const fetched = workspacesQuery.data?.workspaces
    if (!fetched) return
    setWorkspaces(fetched)
    const fresh = freshCurrentWorkspace(useWorkspaceStore.getState().currentWorkspace, fetched)
    if (fresh) setCurrentWorkspace(fresh)
  }, [workspacesQuery.data, setWorkspaces, setCurrentWorkspace])

  // Auto-select first workspace when none is set
  useEffect(() => {
    if (!currentWorkspace && workspaces.length > 0) {
      const ws = workspaces[0]
      setCurrentWorkspace(ws)
      setWorkspaceGroup(ws.id, ws.name, ws.current_plan_name)
    }
  }, [currentWorkspace, workspaces, setCurrentWorkspace])

  // Derive whether workspaces exist from query data directly, bypassing
  // the Zustand sync lag.  Falls back to the store for the case where the
  // query hasn't fired yet but persisted state is available.
  const fetchedWorkspaces = workspacesQuery.data?.workspaces
  const hasWorkspaces = fetchedWorkspaces
    ? fetchedWorkspaces.length > 0
    : workspaces.length > 0

  // Consider loading until the query has settled successfully.
  // isLoading (isPending && isFetching) covers the initial fetch, but we
  // also need to treat the state as "loading" while we have no decisive
  // answer: i.e. no fetched data AND no persisted workspace.
  const settled = workspacesQuery.isFetched || currentWorkspace !== null

  return {
    workspace: currentWorkspace,
    workspaceId: currentWorkspace?.id || '',
    workspaceSlug: currentWorkspace?.slug || '',
    workspaces,
    hasWorkspaces,
    isLoading: !settled,
    error: workspacesQuery.error,
    refetch: workspacesQuery.refetch,
  }
}
