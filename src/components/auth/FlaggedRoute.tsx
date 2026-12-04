import { Navigate } from 'react-router-dom'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { useRouteFlag } from '@/hooks/usePlanFeatures'

interface FlaggedRouteProps {
  flag: string
  children: React.ReactNode
}

export function FlaggedRoute({ flag, children }: FlaggedRouteProps) {
  const state = useRouteFlag(flag)

  if (state === 'loading') {
    return <LoadingSpinner />
  }

  if (state === 'off') {
    return <Navigate to="/" replace />
  }

  return <>{children}</>
}
