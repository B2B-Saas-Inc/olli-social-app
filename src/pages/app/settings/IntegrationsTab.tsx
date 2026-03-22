import { useEffect } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { Linkedin, MessageSquare, Twitter, CheckCircle, RefreshCw, Building2, User } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { integrationsApi } from '@/api/integrations'
import { workspacesApi } from '@/api/workspaces'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { formatDate } from '@/lib/utils'
import type { Integration } from '@/types'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

interface LinkedinOrg {
  id: string
  name: string
  logo_url?: string
  vanity_name?: string
  organization_type?: string
}

const platformConfig = [
  {
    key: 'linkedin',
    name: 'LinkedIn',
    icon: Linkedin,
    description: 'Post to LinkedIn, track analytics, sync connections',
    color: 'text-blue-600',
  },
  {
    key: 'slack',
    name: 'Slack',
    icon: MessageSquare,
    description: 'Send notifications and content to Slack channels',
    color: 'text-purple-600',
  },
  {
    key: 'twitter',
    name: 'Twitter / X',
    icon: Twitter,
    description: 'Post and schedule tweets',
    color: 'text-sky-500',
  },
]

export function IntegrationsTab() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [searchParams, setSearchParams] = useSearchParams()

  // Handle OAuth callback query params
  useEffect(() => {
    const platform = searchParams.get('platform')
    const status = searchParams.get('status')
    const message = searchParams.get('message')

    if (platform && status) {
      if (status === 'connected') {
        toast.success(`${platform.charAt(0).toUpperCase() + platform.slice(1)} connected successfully!`)
        queryClient.invalidateQueries({ queryKey: ['integrations'] })
      } else if (status === 'error') {
        toast.error(message ? `Connection failed: ${decodeURIComponent(message)}` : `Failed to connect ${platform}`)
      }
      // Preserve the tab param so the page stays on integrations after OAuth redirect
      setSearchParams({ tab: 'integrations' }, { replace: true })
    }
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const query = useQuery({
    queryKey: ['integrations', workspaceId],
    queryFn: () => workspacesApi.listIntegrations(workspaceId),
    enabled: !!workspaceId,
  })

  const integrations = query.data ?? []

  const getIntegration = (platform: string) =>
    integrations.find((i) => i.platform === platform && i.status === 'active')

  const linkedinIntegration = getIntegration('linkedin')

  const orgsQuery = useQuery({
    queryKey: ['linkedin-orgs', workspaceId],
    queryFn: () => integrationsApi.linkedin.organizations(workspaceId) as Promise<LinkedinOrg[]>,
    enabled: !!linkedinIntegration && !!workspaceId,
    retry: 1,
    retryDelay: 2000,
  })

  const handleConnect = async (platform: string) => {
    try {
      let url: string
      if (platform === 'linkedin') url = await integrationsApi.linkedin.authorizeUrl(workspaceId)
      else if (platform === 'slack') url = await integrationsApi.slack.authorizeUrl(workspaceId)
      else if (platform === 'twitter') url = await integrationsApi.twitter.authorizeUrl(workspaceId)
      else return
      window.location.href = url
    } catch {
      toast.error(`Failed to connect ${platform}`)
    }
  }

  const handleDisconnect = async (platform: string) => {
    try {
      if (platform === 'linkedin') await integrationsApi.linkedin.disconnect(workspaceId)
      else if (platform === 'slack') await integrationsApi.slack.disconnect(workspaceId)
      else if (platform === 'twitter') await integrationsApi.twitter.disconnect(workspaceId)
      queryClient.invalidateQueries({ queryKey: ['integrations', workspaceId] })
      if (platform === 'linkedin') {
        queryClient.removeQueries({ queryKey: ['linkedin-orgs', workspaceId] })
      }
      toast.success(`${platform} disconnected`)
    } catch {
      toast.error(`Failed to disconnect ${platform}`)
    }
  }

  const handleSelectOrg = async (org: LinkedinOrg) => {
    try {
      await integrationsApi.linkedin.selectOrganization(workspaceId, org.id, org.name, org.logo_url)
      queryClient.invalidateQueries({ queryKey: ['integrations', workspaceId] })
      toast.success(`Company page "${org.name}" selected`)
    } catch {
      toast.error('Failed to select company page')
    }
  }

  if (!workspaceId || query.isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-4">
      {platformConfig.map((platform) => {
        const integration = getIntegration(platform.key)
        const isConnected = !!integration
        const platformUser = integration?.platform_user as Record<string, string | undefined> | undefined

        return (
          <Card key={platform.key}>
            <CardContent className="p-6">
              <div className="flex items-start justify-between">
                <div className="flex items-start gap-4">
                  <div className={`flex h-12 w-12 items-center justify-center rounded-lg bg-muted ${platform.color} flex-shrink-0`}>
                    <platform.icon className="h-6 w-6" />
                  </div>
                  <div>
                    <h3 className="font-semibold">{platform.name}</h3>
                    <p className="text-sm text-muted-foreground">{platform.description}</p>
                    {isConnected && (
                      <div className="mt-2 space-y-1">
                        <div className="flex items-center gap-3">
                          <Badge variant="secondary" className="bg-green-100 text-green-700">
                            <CheckCircle className="mr-1 h-3 w-3" /> Connected
                          </Badge>
                          {integration.token_expired && (
                            <Badge variant="destructive">Token Expired</Badge>
                          )}
                          {integration.last_sync_at && (
                            <span className="text-xs text-muted-foreground">
                              Last sync: {formatDate(integration.last_sync_at)}
                            </span>
                          )}
                        </div>
                        {platformUser?.display_name && (
                          <div className="flex items-center gap-1.5 text-sm text-muted-foreground">
                            <User className="h-3.5 w-3.5" />
                            <span>{platformUser.display_name}</span>
                          </div>
                        )}
                      </div>
                    )}
                  </div>
                </div>
                <div className="flex items-center gap-2 flex-shrink-0">
                  {isConnected ? (
                    <>
                      {platform.key === 'linkedin' && (
                        <Button
                          variant="outline"
                          size="sm"
                          onClick={() => {
                            integrationsApi.linkedin.sync(workspaceId)
                              .then(() => toast.success('Sync started'))
                              .catch(() => toast.error('Sync failed'))
                          }}
                        >
                          <RefreshCw className="mr-1 h-3 w-3" /> Sync
                        </Button>
                      )}
                      <RequireAdmin>
                        <Button variant="outline" size="sm" onClick={() => handleDisconnect(platform.key)}>
                          Disconnect
                        </Button>
                      </RequireAdmin>
                    </>
                  ) : (
                    <RequireAdmin>
                      <Button onClick={() => handleConnect(platform.key)}>
                        Connect
                      </Button>
                    </RequireAdmin>
                  )}
                </div>
              </div>

              {/* LinkedIn company page selector */}
              {platform.key === 'linkedin' && isConnected && (
                <div className="mt-4 pt-4 border-t">
                  <div className="flex items-center gap-2 mb-2">
                    <Building2 className="h-4 w-4 text-muted-foreground" />
                    <span className="text-sm font-medium">Company Page</span>
                  </div>
                  {orgsQuery.isLoading ? (
                    <p className="text-sm text-muted-foreground">Loading company pages...</p>
                  ) : orgsQuery.isError ? (
                    <div className="space-y-2">
                      <p className="text-sm text-muted-foreground">
                        Could not load company pages. This may be due to LinkedIn API rate limits or expired permissions.
                      </p>
                      <div className="flex items-center gap-2">
                        <Button variant="outline" size="sm" onClick={() => orgsQuery.refetch()}>
                          <RefreshCw className="mr-1 h-3 w-3" /> Retry
                        </Button>
                        <Button variant="ghost" size="sm" onClick={() => handleConnect('linkedin')}>
                          Reconnect LinkedIn
                        </Button>
                      </div>
                    </div>
                  ) : (orgsQuery.data?.length ?? 0) > 0 ? (
                    <div className="space-y-1">
                      <Select
                        value={platformUser?.selected_organization_id || ''}
                        onValueChange={(orgId) => {
                          const org = (orgsQuery.data as LinkedinOrg[]).find((o) => o.id === orgId)
                          if (org) handleSelectOrg(org)
                        }}
                      >
                        <SelectTrigger className="w-72">
                          <SelectValue placeholder="Select a company page to post on behalf of..." />
                        </SelectTrigger>
                        <SelectContent>
                          {(orgsQuery.data as LinkedinOrg[]).map((org) => (
                            <SelectItem key={org.id} value={org.id}>
                              {org.name}
                            </SelectItem>
                          ))}
                        </SelectContent>
                      </Select>
                      {platformUser?.selected_organization_name && (
                        <p className="text-xs text-muted-foreground">
                          Posting as: <span className="font-medium">{platformUser.selected_organization_name}</span>
                        </p>
                      )}
                    </div>
                  ) : (
                    <div className="space-y-2">
                      <p className="text-sm text-muted-foreground">
                        No company pages found. You must be an administrator of a LinkedIn company page to link it here.
                      </p>
                      <Button variant="outline" size="sm" onClick={() => orgsQuery.refetch()}>
                        <RefreshCw className="mr-1 h-3 w-3" /> Refresh
                      </Button>
                    </div>
                  )}
                </div>
              )}
            </CardContent>
          </Card>
        )
      })}
    </div>
  )
}
