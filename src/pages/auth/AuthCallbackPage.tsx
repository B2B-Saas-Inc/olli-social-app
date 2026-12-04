import { useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAuthStore } from '@/stores/authStore'
import { authApi } from '@/api/auth'
import { setToken } from '@/api/client'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

export default function AuthCallbackPage() {
  const navigate = useNavigate()
  const setAuth = useAuthStore((s) => s.setAuth)

  useEffect(() => {
    const params = new URLSearchParams(window.location.search)
    const token = params.get('token')

    if (!token) {
      navigate('/login', { replace: true })
      return
    }

    setToken(token)

    authApi.getProfile()
      .then((user) => {
        setAuth(user, token)
        // Google sign-in leaves the app, so return to a pending invitation here
        const invitationToken = localStorage.getItem('olli_invitation_token')
        localStorage.removeItem('olli_invitation_token')
        navigate(invitationToken ? `/invitations/${invitationToken}/accept` : '/', { replace: true })
      })
      .catch(() => {
        navigate('/login', { replace: true })
      })
  }, [])

  return <LoadingSpinner />
}
