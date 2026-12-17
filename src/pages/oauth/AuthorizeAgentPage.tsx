import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useLocation } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { ShieldCheckIcon } from '@olli-social/icons/react'
import { agentConnectionsApi } from '@/api/agentConnections'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { useAuthStore } from '@/stores/authStore'
import { parseAuthorizationRequest } from '@/utils/agentAuthorization'
import { rememberPath } from '@/utils/linkedPath'

/**
 * Where an AI assistant sends a person to approve its access to Olli. The
 * person signs in if needed, sees which app is asking and where the answer
 * goes, and allows or refuses. Nothing is granted until they choose Allow.
 */
export default function AuthorizeAgentPage() {
  const location = useLocation()
  const isAuthenticated = useAuthStore((s) => s.isAuthenticated)
  const request = useMemo(() => parseAuthorizationRequest(location.search), [location.search])
  const [deciding, setDeciding] = useState(false)
  const [failure, setFailure] = useState<string | null>(null)

  useEffect(() => {
    document.title = 'Connect an assistant to Olli Social'
  }, [])

  const preview = useQuery({
    queryKey: ['agent-authorization', request],
    queryFn: () => agentConnectionsApi.preview(request!),
    enabled: isAuthenticated && !!request,
    retry: false,
  })

  if (!request) {
    return (
      <Shell title="This link is incomplete">
        <p className="text-sm text-muted-foreground">
          The request from your assistant is missing information. Go back to the assistant and start connecting again.
        </p>
      </Shell>
    )
  }

  if (!isAuthenticated) {
    rememberPath(`${location.pathname}${location.search}`)
    return <Navigate to="/login" state={{ from: location }} replace />
  }

  const decide = async (approve: boolean) => {
    setDeciding(true)
    setFailure(null)
    try {
      window.location.assign(await agentConnectionsApi.decide(request, approve))
    } catch {
      setFailure('Could not record your answer. Try again.')
      setDeciding(false)
    }
  }

  if (preview.isLoading) {
    return (
      <Shell title="Checking the request">
        <p className="text-sm text-muted-foreground" role="status">One moment.</p>
      </Shell>
    )
  }

  if (preview.isError || !preview.data) {
    return (
      <Shell title="This request cannot be approved">
        <p className="text-sm text-muted-foreground">
          Olli does not recognize the app or the address it asked to return to, so nothing was shared. Go back to the
          assistant and start connecting again.
        </p>
        <Button asChild variant="outline">
          <Link to="/">Go to Olli</Link>
        </Button>
      </Shell>
    )
  }

  const { client_name, redirect_host, user_email } = preview.data

  return (
    <Shell title={`Allow ${client_name} to use Olli Social?`}>
      <dl className="space-y-3 text-sm">
        <div>
          <dt className="font-medium">Signed in as</dt>
          <dd className="text-muted-foreground">{user_email}</dd>
        </div>
        <div>
          <dt className="font-medium">After you answer, you return to</dt>
          <dd className="break-all text-muted-foreground">{redirect_host}</dd>
        </div>
      </dl>
      <div className="space-y-2 text-sm">
        <p className="font-medium">{client_name} will be able to act as you in Olli:</p>
        <ul className="list-disc space-y-1 pl-5 text-muted-foreground">
          <li>Read your workspaces, posts, campaigns, calendar and analytics</li>
          <li>Create, schedule and publish posts to the social accounts you can post to</li>
          <li>Manage campaigns, teams and invitations where your role allows it</li>
        </ul>
        <p className="text-muted-foreground">
          It cannot change your password, create API keys or delete your account. You can disconnect it at any time under
          Connect with an agent.
        </p>
      </div>
      <p className="text-sm text-muted-foreground">
        Only allow this if you started connecting {client_name} yourself and recognize the address above.
      </p>
      {failure && <p className="text-sm text-destructive" role="alert">{failure}</p>}
      <div className="flex justify-end gap-2">
        <Button type="button" variant="outline" disabled={deciding} onClick={() => decide(false)}>
          Cancel
        </Button>
        <Button type="button" disabled={deciding} onClick={() => decide(true)}>
          Allow
        </Button>
      </div>
    </Shell>
  )
}

function Shell({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <main className="flex min-h-screen items-center justify-center bg-background px-4 py-8">
      <Card className="w-full max-w-md">
        <CardHeader className="space-y-3">
          <ShieldCheckIcon size={28} className="text-icon-secondary" aria-hidden />
          <CardTitle className="text-xl">{title}</CardTitle>
        </CardHeader>
        <CardContent className="space-y-5">{children}</CardContent>
      </Card>
    </main>
  )
}
