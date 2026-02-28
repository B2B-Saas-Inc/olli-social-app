import { useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { workspacesApi } from '@/api/workspaces'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

export function WorkspaceRedirect() {
  const navigate = useNavigate()

  const { data, isError } = useQuery({
    queryKey: ['workspaces'],
    queryFn: () => workspacesApi.list(),
    retry: 1,
  })

  useEffect(() => {
    if (data) {
      if (data.workspaces.length > 0) {
        navigate(`/app/${data.workspaces[0].slug}/dashboard`, { replace: true })
      } else {
        navigate('/onboarding', { replace: true })
      }
    }
  }, [data, navigate])

  useEffect(() => {
    if (isError) {
      // Auth errors are handled by the axios interceptor (redirects to /login)
      // Non-auth errors: send to onboarding so user can create a workspace
      navigate('/onboarding', { replace: true })
    }
  }, [isError, navigate])

  return <LoadingSpinner />
}
