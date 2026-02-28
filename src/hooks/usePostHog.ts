import { useCallback } from 'react'
import { useWorkspace } from './useWorkspace'
import { trackEvent } from '@/lib/posthog'

export function usePostHog() {
  const { workspaceId } = useWorkspace()

  const track = useCallback(
    (event: string, properties?: Record<string, unknown>) => {
      trackEvent(event, {
        workspace_id: workspaceId,
        ...properties,
      })
    },
    [workspaceId]
  )

  return { track }
}
