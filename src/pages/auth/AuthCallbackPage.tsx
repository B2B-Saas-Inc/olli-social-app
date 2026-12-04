import { useEffect, useRef } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAuthStore } from '@/stores/authStore'
import { authApi } from '@/api/auth'
import { setToken } from '@/api/client'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

export default function AuthCallbackPage() {
const navigate = useNavigate()
const setAuth = useAuthStore((s) => s.setAuth)
// A code works once, and StrictMode runs effects twice in development
const started = useRef(false)

useEffect(() => {
if (started.current) return
started.current = true

const params = new URLSearchParams(window.location.search)
const code = params.get('code')
// For an API that still redirects with the JWT itself. Remove once the API issues codes.
const legacyToken = params.get('token')

if (!code && !legacyToken) {
navigate('/login', { replace: true })
return
}

const signIn = async () => {
const token = code ? await authApi.exchangeOAuthCode(code) : legacyToken!
setToken(token)
const user = await authApi.getProfile()
setAuth(user, token)
// Google sign-in leaves the app, so return to a pending invitation here
const invitationToken = localStorage.getItem('olli_invitation_token')
localStorage.removeItem('olli_invitation_token')
navigate(invitationToken ? `/invitations/${invitationToken}/accept` : '/', { replace: true })
}

signIn().catch(() => {
navigate('/login', { replace: true })
})
}, [])

return <LoadingSpinner />
}
