import { Navigate } from 'react-router-dom'
import { useWorkspace } from '@/hooks/useWorkspace'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

export default function HomeFeedPage() {
  const { workspace, isLoading } = useWorkspace()

  if (isLoading) {
    return <LoadingSpinner />
  }

  return <Navigate to={`/app/${workspace?.slug}/dashboard`} replace />
}
