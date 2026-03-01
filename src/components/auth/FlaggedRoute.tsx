import { Navigate, useParams } from 'react-router-dom'
import { useModuleFlag } from '@/hooks/usePlanFeatures'

interface FlaggedRouteProps {
  flag: string
  children: React.ReactNode
}

export function FlaggedRoute({ flag, children }: FlaggedRouteProps) {
  const { workspaceSlug } = useParams<{ workspaceSlug: string }>()
  const enabled = useModuleFlag(flag)

  if (!enabled) {
    return <Navigate to={`/app/${workspaceSlug}/dashboard`} replace />
  }

  return <>{children}</>
}
