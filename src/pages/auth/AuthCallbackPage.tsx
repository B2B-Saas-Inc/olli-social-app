import { useEffect, useRef } from 'react'
import { useNavigate } from 'react-router-dom'
import { useAuthStore } from '@/stores/authStore'
import { authApi } from '@/api/auth'
import { setToken } from '@/api/client'
import { takeLinkedPath } from '@/utils/linkedPath'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

export default function AuthCallbackPage() {
const navigate = useNavigate()
const setAuth = useAuthStore((s) => s.setAuth)
// A code works once, and StrictMode runs effects twice in development
const started = useRef(false)

useEffect(() => {
if (started.current) return
started.current = true

const code = new URLSearchParams(window.location.search).get('code')

if (!code) {
navigate('/login', { replace: true })
return
}

const signIn = async () => {
const token = await authApi.exchangeOAuthCode(code)
setToken(token)
const user = await authApi.getProfile()
setAuth(user, token)
// Google sign-in leaves the app, so return to a pending invitation here
const invitationToken = localStorage.getItem('olli_invitation_token')
localStorage.removeItem('olli_invitation_token')
navigate(invitationToken ? `/invitations/${invitationToken}/accept` : takeLinkedPath() ?? '/', { replace: true })
}

signIn().catch(() => {
navigate('/login', { replace: true })
})
}, [])

return <LoadingSpinner />
}
