import { useEffect } from 'react'
import { useRole } from './useRole'
import { useWorkspace } from './useWorkspace'
import { setAnalyticsContext, setWorkspaceGroup } from '@/lib/posthog'

/**
 * Keeps PostHog's workspace group and the workspace_id, role and plan sent with
 * every event (spec 17) in step with the workspace in use, including after a
 * switch.
 */
export function useAnalyticsContext() {
  const { workspace } = useWorkspace()
  const { currentRole, isLoading } = useRole()
  const workspaceId = workspace?.id
  const name = workspace?.name
  const plan = workspace?.current_plan_name ?? null

  useEffect(() => {
    if (!workspaceId || isLoading) return
    setWorkspaceGroup(workspaceId, name ?? '', plan)
    setAnalyticsContext({ workspaceId, role: currentRole, plan })
  }, [workspaceId, name, plan, currentRole, isLoading])
}
