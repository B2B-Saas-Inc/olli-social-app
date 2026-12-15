import { useCallback } from 'react'
import { trackEvent } from '@/lib/posthog'
import { useRole } from './useRole'
import { useWorkspace } from './useWorkspace'

// Spec 17: every product event carries the workspace, the person's role in it and
// the workspace's plan, so events can be split without joining person data.
export function useTrack() {
  const { workspace } = useWorkspace()
  const { currentRole } = useRole()

  const workspaceId = workspace?.id
  const plan = workspace?.current_plan_name || 'free'

  return useCallback(
    (event: string, properties?: Record<string, unknown>) => {
      trackEvent(event, { workspace_id: workspaceId, role: currentRole, plan, ...properties })
    },
    [workspaceId, currentRole, plan],
  )
}
