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
        navigate('/app', { replace: true })
      })
      .catch(() => {
        navigate('/login', { replace: true })
      })
  }, [])

  return <LoadingSpinner />
}
