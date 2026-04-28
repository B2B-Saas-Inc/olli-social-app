import { useEffect } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { workspacesApi } from '@/api/workspaces'
import { setWorkspaceGroup } from '@/lib/posthog'

export function useWorkspace() {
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

  // Auto-select first workspace when none is set
  useEffect(() => {
    if (!currentWorkspace && workspaces.length > 0) {
      const ws = workspaces[0]
      setCurrentWorkspace(ws)
      setWorkspaceGroup(ws.id, ws.name, ws.current_plan_name)
    }
  }, [currentWorkspace, workspaces, setCurrentWorkspace])

  // Derive whether workspaces actually exist from query data,
  // not from Zustand (which lags behind by one render due to useEffect sync).
  const queryWorkspaces = workspacesQuery.data?.workspaces
  const hasWorkspaces = queryWorkspaces ? queryWorkspaces.length > 0 : workspaces.length > 0

  return {
    workspace: currentWorkspace,
    workspaceId: currentWorkspace?.id || '',
    workspaceSlug: currentWorkspace?.slug || '',
    workspaces,
    hasWorkspaces,
    isLoading: workspacesQuery.isLoading,
    error: workspacesQuery.error,
    refetch: workspacesQuery.refetch,
  }
}
