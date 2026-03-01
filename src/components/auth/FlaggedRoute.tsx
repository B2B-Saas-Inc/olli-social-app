import { Navigate } from 'react-router-dom'
import { useModuleFlag } from '@/hooks/usePlanFeatures'

interface FlaggedRouteProps {
  flag: string
  children: React.ReactNode
}

export function FlaggedRoute({ flag, children }: FlaggedRouteProps) {
  const enabled = useModuleFlag(flag)

  if (!enabled) {
    return <Navigate to="/" replace />
  }

  return <>{children}</>
}
