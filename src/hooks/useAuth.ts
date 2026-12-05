import { useCallback, useEffect } from 'react'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { useAuthStore } from '@/stores/authStore'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { authApi, isUnconfirmedError } from '@/api/auth'
import { identifyUser, resetPostHog } from '@/lib/posthog'
import { profileQueryOptions, storeSavedProfile } from '@/lib/profileSync'
import { takeLinkedPath } from '@/utils/linkedPath'
import type { LoginInput, SignupInput } from '@/types'

export function useAuth() {
  const { user, isAuthenticated, setAuth, setUser, logout: clearAuth } = useAuthStore()
  const { clearWorkspaces } = useWorkspaceStore()
  const navigate = useNavigate()
  const [searchParams] = useSearchParams()
  const queryClient = useQueryClient()

  // Refreshes the stored user, which is otherwise as old as the sign-in
  const profileQuery = useQuery({
    ...profileQueryOptions(() => authApi.getProfile(), setUser),
    enabled: isAuthenticated,
    retry: false,
    staleTime: 1000 * 60 * 5,
  })

  // Identify user on app load / rehydration
  useEffect(() => {
    if (user && isAuthenticated) {
      identifyUser({
        id: user.id,
        email: user.email,
        display_name: user.display_name,
        superadmin: user.superadmin,
      })
    }
  }, [user, isAuthenticated])

  const loginMutation = useMutation({
    mutationFn: (data: LoginInput) => authApi.login(data),
    onSuccess: (loggedInUser) => {
      const token = localStorage.getItem('olli_jwt') || ''
      setAuth(loggedInUser, token)
      identifyUser({
        id: loggedInUser.id,
        email: loggedInUser.email,
        display_name: loggedInUser.display_name,
        superadmin: loggedInUser.superadmin,
      })
      toast.success('Welcome back!')
      const invitationToken = searchParams.get('invitation_token') || localStorage.getItem('olli_invitation_token')
      if (invitationToken) {
        localStorage.removeItem('olli_invitation_token')
        navigate(`/invitations/${invitationToken}/accept`)
      } else {
        navigate(takeLinkedPath() ?? '/')
      }
    },
    onError: (error) => {
      // LoginPage explains this one in place, next to a resend button
      if (!isUnconfirmedError(error)) toast.error('Invalid email or password')
    },
  })

  const signupMutation = useMutation({
    mutationFn: (data: SignupInput) => authApi.signup(data),
    onSuccess: () => {
      toast.success('Account created! Please check your email to confirm.')
    },
    onError: () => {
      toast.error('Signup failed. Please try again.')
    },
  })

  const logoutFn = useCallback(async () => {
    try {
      await authApi.logout()
    } finally {
      clearAuth()
      clearWorkspaces()
      queryClient.clear()
      // Reset PostHog session
      if (resetPostHog()) window.location.assign('/login')
      else navigate('/login')
    }
  }, [clearAuth, clearWorkspaces, queryClient, navigate])

  const updateProfileMutation = useMutation({
    mutationFn: (data: Partial<{ display_name: string; photo_url: string; job_title: string; ai_instructions: string }>) =>
      authApi.updateProfile(data),
    onSuccess: async (updatedUser) => {
      await storeSavedProfile(queryClient, updatedUser, setUser)
      identifyUser({
        id: updatedUser.id,
        email: updatedUser.email,
        display_name: updatedUser.display_name,
        superadmin: updatedUser.superadmin,
      })
      toast.success('Profile updated')
    },
    onError: () => {
      toast.error('Failed to update profile')
    },
  })

  return {
    user,
    isAuthenticated,
    profileQuery,
    login: loginMutation.mutate,
    loginLoading: loginMutation.isPending,
    unconfirmedEmail: isUnconfirmedError(loginMutation.error) ? loginMutation.variables?.email : undefined,
    signup: signupMutation.mutate,
    signupLoading: signupMutation.isPending,
    logout: logoutFn,
    updateProfile: updateProfileMutation.mutate,
    updateProfileLoading: updateProfileMutation.isPending,
  }
}
