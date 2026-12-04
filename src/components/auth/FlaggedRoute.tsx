import { Navigate } from 'react-router-dom'
import { useModuleFlag, usePlanFeatures } from '@/hooks/usePlanFeatures'
import { useWorkspace } from '@/hooks/useWorkspace'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

interface FlaggedRouteProps {
  flag: string
  children: React.ReactNode
}

export function FlaggedRoute({ flag, children }: FlaggedRouteProps) {
  const { workspaceSlug } = useWorkspace()
  const { isLoading } = usePlanFeatures(workspaceSlug)
  const enabled = useModuleFlag(flag)

  if (!enabled) {
    // A page opened from a link arrives before the flags do: wait, don't turn it away
    if (!workspaceSlug || isLoading) return <LoadingSpinner />
    return <Navigate to="/" replace />
  }

  return <>{children}</>
}
