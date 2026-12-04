import { useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { Linkedin, MessageSquare, CheckCircle, RefreshCw, Building2 } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import { useAuthStore } from '@/stores/authStore'
import { integrationsApi } from '@/api/integrations'
import { workspacesApi } from '@/api/workspaces'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { RequireAdmin } from '@/components/shared/RequireAdmin'
import { SocialAccountsSection } from '@/components/settings/SocialAccountsSection'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { formatDate } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import type { Integration } from '@/types'

interface LinkedinOrg {
  id: string
  name: string
  logo_url?: string
}

export function IntegrationsTab() {
  const { workspaceId } = useWorkspace()

  if (!workspaceId) return <LoadingSpinner />

  return (
    <div className="space-y-8">
      <SocialAccountsSection workspaceId={workspaceId} />
      <WorkspaceTools workspaceId={workspaceId} />
    </div>
  )
}

/** Workspace-wide settings: Slack, and which LinkedIn page analytics follow. */
function WorkspaceTools({ workspaceId }: { workspaceId: string }) {
  const queryClient = useQueryClient()
  const { isAdmin } = useRole()
  const userId = useAuthStore((s) => s.user?.id)

  const query = useQuery({
    queryKey: ['integrations', workspaceId],
    queryFn: () => workspacesApi.listIntegrations(workspaceId),
    enabled: !!workspaceId,
  })

  const active: Integration[] = (query.data ?? []).filter((i) => i.status === 'active')
  const slack = active.find((i) => i.platform === 'slack')
  const linkedin =
    active.find((i) => i.platform === 'linkedin' && i.user_id === userId) ??
    active.find((i) => i.platform === 'linkedin')
  const selected = linkedin?.platform_user as Record<string, string | undefined> | undefined

  const orgsQuery = useQuery({
    queryKey: ['linkedin-orgs', workspaceId],
    queryFn: () => integrationsApi.linkedin.organizations(workspaceId) as Promise<LinkedinOrg[]>,
    enabled: !!linkedin && isAdmin,
    retry: 1,
    retryDelay: 2000,
  })

  const act = async (action: () => Promise<unknown>, success: string, failure: string) => {
    try {
      await action()
      toast.success(success)
      queryClient.invalidateQueries({ queryKey: ['integrations', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['social-accounts', workspaceId] })
    } catch (error) {
      toast.error(apiErrorMessage(error, failure))
    }
  }

  return (
    <section className="space-y-4" aria-labelledby="workspace-tools-heading">
      <h2 id="workspace-tools-heading" className="text-lg font-semibold">Workspace</h2>

      {linkedin && (
        <RequireAdmin>
          <Card>
            <CardContent className="space-y-3 p-6">
              <div className="flex flex-wrap items-center justify-between gap-3">
                <div className="flex items-center gap-2">
                  <Building2 className="h-4 w-4 text-muted-foreground" />
                  <h3 className="font-semibold">LinkedIn analytics page</h3>
                </div>
                <Button
                  variant="outline"
                  size="sm"
                  onClick={() => act(() => integrationsApi.linkedin.sync(workspaceId), 'Sync started.', 'Sync failed.')}
                >
                  <RefreshCw className="mr-1 h-3 w-3" /> Sync now
                </Button>
              </div>
              {linkedin.last_sync_at && (
                <p className="text-xs text-muted-foreground">Last sync: {formatDate(linkedin.last_sync_at)}</p>
              )}
              {orgsQuery.isLoading ? (
                <p className="text-sm text-muted-foreground">Loading company pages...</p>
              ) : orgsQuery.isError ? (
                <div className="flex items-center gap-3">
                  <p className="text-sm text-muted-foreground">LinkedIn did not return your company pages.</p>
                  <Button variant="outline" size="sm" onClick={() => orgsQuery.refetch()}>Retry</Button>
                </div>
              ) : (orgsQuery.data?.length ?? 0) > 0 ? (
                <Select
                  value={selected?.selected_organization_id || ''}
                  onValueChange={(orgId) => {
                    const org = orgsQuery.data?.find((o) => o.id === orgId)
                    if (org) {
                      act(
                        () => integrationsApi.linkedin.selectOrganization(workspaceId, org.id, org.name, org.logo_url),
                        `Analytics now follow ${org.name}.`,
                        'The page did not change.'
                      )
                    }
                  }}
                >
                  <SelectTrigger className="w-72" aria-label="Company page used for analytics">
                    <SelectValue placeholder="Choose a company page" />
                  </SelectTrigger>
                  <SelectContent>
                    {orgsQuery.data?.map((org) => <SelectItem key={org.id} value={org.id}>{org.name}</SelectItem>)}
                  </SelectContent>
                </Select>
              ) : (
                <p className="text-sm text-muted-foreground">
                  <Linkedin className="mr-1 inline h-3.5 w-3.5" />
                  No company pages found. LinkedIn only lists pages you administer.
                </p>
              )}
            </CardContent>
          </Card>
        </RequireAdmin>
      )}

      <Card>
        <CardContent className="flex flex-wrap items-center justify-between gap-4 p-6">
          <div className="flex items-start gap-4">
            <div className="flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-lg bg-muted text-purple-600">
              <MessageSquare className="h-6 w-6" />
            </div>
            <div>
              <h3 className="font-semibold">Slack</h3>
              <p className="text-sm text-muted-foreground">Send notifications and content to Slack channels</p>
              {slack && (
                <Badge variant="secondary" className="mt-2 bg-green-100 text-green-700">
                  <CheckCircle className="mr-1 h-3 w-3" /> Connected
                </Badge>
              )}
            </div>
          </div>
          <RequireAdmin>
            {slack ? (
              <Button
                variant="outline"
                size="sm"
                onClick={() => act(() => integrationsApi.slack.disconnect(workspaceId), 'Slack disconnected.', 'Disconnecting failed.')}
              >
                Disconnect
              </Button>
            ) : (
              <Button
                onClick={async () => {
                  try {
                    window.location.href = await integrationsApi.slack.authorizeUrl(workspaceId)
                  } catch (error) {
                    toast.error(apiErrorMessage(error, 'Could not start the Slack connection.'))
                  }
                }}
              >
                Connect
              </Button>
            )}
          </RequireAdmin>
        </CardContent>
      </Card>
    </section>
  )
}
