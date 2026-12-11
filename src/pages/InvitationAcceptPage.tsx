import { useEffect } from 'react'
import { useParams, useNavigate, Link } from 'react-router-dom'
import { useQuery, useMutation } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { CheckCircle, XCircle, Loader2 } from 'lucide-react'
import { workspacesApi } from '@/api/workspaces'
import { useAuthStore } from '@/stores/authStore'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'

export default function InvitationAcceptPage() {
  const { token } = useParams<{ token: string }>()
  const navigate = useNavigate()
  const { isAuthenticated } = useAuthStore()

  const { data: invitation, isLoading, isError, error } = useQuery({
    queryKey: ['invitation', token],
    queryFn: () => workspacesApi.lookupInvitation(token!),
    enabled: !!token,
    retry: false,
  })

  const acceptMut = useMutation({
    mutationFn: () => workspacesApi.acceptInvitationByToken(token!),
    onSuccess: (data) => {
      localStorage.removeItem('olli_invitation_token')
      toast.success(`Joined ${data.workspace_name}!`)
      navigate('/')
    },
    onError: (err: any) => {
      const msg = err?.response?.data?.error?.message || 'Failed to accept invitation.'
      toast.error(msg)
    },
  })

  // Persist invitation token so it survives signup → confirm email → login flow
  useEffect(() => {
    if (token) {
      localStorage.setItem('olli_invitation_token', token)
    }
  }, [token])

  // Forget a dead link, so it does not hijack every later sign-in
  useEffect(() => {
    if (isError) {
      localStorage.removeItem('olli_invitation_token')
    }
  }, [isError])

  // If already authenticated, auto-accept
  useEffect(() => {
    if (isAuthenticated && invitation && !acceptMut.isPending && !acceptMut.isSuccess && !acceptMut.isError) {
      acceptMut.mutate()
    }
  }, [isAuthenticated, invitation])

  if (isLoading) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-background">
        <Loader2 className="h-8 w-8 animate-spin text-muted-foreground" />
      </div>
    )
  }

  if (isError) {
    const status = (error as any)?.response?.status
    const errorMsg = (error as any)?.response?.data?.error?.message || 'This invitation is no longer valid.'
    return (
      <div className="flex min-h-screen items-center justify-center bg-background px-4">
        <Card className="w-full max-w-md">
          <CardContent className="flex flex-col items-center gap-4 pt-8 pb-8">
            <XCircle className="h-12 w-12 text-destructive" />
            <p className="text-center text-muted-foreground">{errorMsg}</p>
            <Link to="/login">
              <Button variant="outline">Go to Login</Button>
            </Link>
          </CardContent>
        </Card>
      </div>
    )
  }

  if (!invitation) return null

  // Accepting in progress
  if (acceptMut.isPending) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-background">
        <Card className="w-full max-w-md">
          <CardContent className="flex flex-col items-center gap-4 pt-8 pb-8">
            <Loader2 className="h-8 w-8 animate-spin" />
            <p className="text-muted-foreground">Joining {invitation.workspace_name}...</p>
          </CardContent>
        </Card>
      </div>
    )
  }

  // Successfully accepted
  if (acceptMut.isSuccess) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-background">
        <Card className="w-full max-w-md">
          <CardContent className="flex flex-col items-center gap-4 pt-8 pb-8">
            <CheckCircle className="h-12 w-12 text-status-positive-text" />
            <p className="text-muted-foreground">Redirecting...</p>
          </CardContent>
        </Card>
      </div>
    )
  }

  // Not authenticated — show invitation details and prompt to sign in/up
  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <Card className="w-full max-w-md">
        <CardHeader className="text-center">
          <CardTitle className="text-xl">You've been invited</CardTitle>
        </CardHeader>
        <CardContent className="flex flex-col items-center gap-4">
          {invitation.workspace_logo_url && (
            <img src={invitation.workspace_logo_url} alt="" className="h-16 w-16 rounded-lg" />
          )}
          <div className="text-center">
            <p className="text-lg font-semibold">{invitation.workspace_name}</p>
            <p className="text-sm text-muted-foreground">
              {invitation.inviter_name} invited you to join as <span className="font-medium">{invitation.role}</span>
            </p>
          </div>
          {acceptMut.isError && (
            <p role="alert" className="text-center text-sm text-destructive">
              {(acceptMut.error as any)?.response?.data?.error?.message || 'Failed to accept invitation.'}
            </p>
          )}
          <div className="flex flex-col gap-2 w-full mt-2">
            <Link to={`/login?invitation_token=${token}`} className="w-full">
              <Button className="w-full">Sign in to accept</Button>
            </Link>
            <Link to={`/signup?invitation_token=${token}`} className="w-full">
              <Button variant="outline" className="w-full">Create an account</Button>
            </Link>
          </div>
        </CardContent>
      </Card>
    </div>
  )
}
