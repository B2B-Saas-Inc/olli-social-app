import { useEffect, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { AtSign, Cloud, Youtube, Facebook, Instagram, Linkedin, Lock, RefreshCw, Twitter, type LucideIcon } from 'lucide-react'
import { socialAccountsApi } from '@/api/socialAccounts'
import { CompanyPagePicker } from '@/components/settings/CompanyPagePicker'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { usePlanFeatures } from '@/hooks/usePlanFeatures'
import { useWorkspace } from '@/hooks/useWorkspace'
import { PLATFORM_NAMES, accountKind } from '@/lib/social'
import { getInitials } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { BILLING_PATH } from '@/utils/subscription'
import type { SocialAccount, SocialPlatform } from '@/types'

interface PlatformSetup {
  key: SocialPlatform
  icon: LucideIcon
  color: string
  note: string
  buttons: { label: string; accountType?: SocialAccount['account_type'] }[]
}

const PLATFORMS: PlatformSetup[] = [
  {
    key: 'linkedin',
    icon: Linkedin,
    color: 'text-status-info-text',
    note: 'Connects your profile and the company pages you administer.',
    buttons: [{ label: 'Connect LinkedIn' }],
  },
  {
    key: 'youtube', icon: Youtube, color: 'text-status-negative-text',
    note: 'Upload videos to a YouTube channel you manage.', buttons: [{ label: 'Connect YouTube' }],
  },
  {
    key: 'bluesky', icon: Cloud, color: 'text-status-info-text',
    note: 'Publish text and images from a Bluesky-hosted account.',
    buttons: [{ label: 'Connect Bluesky' }],
  },
  {
    key: 'threads',
    icon: AtSign,
    color: 'text-foreground',
    note: 'Connect your Threads profile to publish text and images.',
    buttons: [{ label: 'Connect Threads' }],
  },
  {
    key: 'instagram',
    icon: Instagram,
    color: 'text-text-link',
    note: 'Needs a creator or business account and a Meta business portfolio. Instagram does not let apps post to other accounts.',
    buttons: [
      { label: 'Add creator account', accountType: 'personal' },
      { label: 'Add company account', accountType: 'organization' },
    ],
  },
  {
    key: 'twitter',
    icon: Twitter,
    color: 'text-status-info-text',
    note: 'To add a second handle, switch accounts on x.com before connecting.',
    buttons: [
      { label: 'Add personal account', accountType: 'personal' },
      { label: 'Add company account', accountType: 'organization' },
    ],
  },
  {
    key: 'facebook',
    icon: Facebook,
    color: 'text-text-link',
    note: 'Connects the Pages you manage. Facebook does not let apps post to personal profiles.',
    buttons: [{ label: 'Connect Facebook Pages' }],
  },
]

export function SocialAccountsSection({ workspaceId }: { workspaceId: string }) {
  const queryClient = useQueryClient()
  const [searchParams, setSearchParams] = useSearchParams()
  const [disconnecting, setDisconnecting] = useState<SocialAccount[] | null>(null)
  const [busy, setBusy] = useState(false)
  const { workspaceSlug } = useWorkspace()
  const plan = usePlanFeatures(workspaceSlug)
  // X bills Olli for every call, so only the Team plan and up can use it.
  const xLocked = plan.workspaceData?.features.x_publishing === false

  // Outcome of the OAuth round trip.
  useEffect(() => {
    const platform = searchParams.get('platform')
    const status = searchParams.get('status')
    if (!platform || !status) return

    const name = PLATFORM_NAMES[platform as SocialPlatform] ?? platform
    if (status === 'connected') toast.success(`${name} connected.`)
    else toast.error(`${name} did not connect. ${searchParams.get('message') ?? ''}`.trim(), { duration: 10_000 })
    queryClient.invalidateQueries({ queryKey: ['social-accounts'] })
    queryClient.invalidateQueries({ queryKey: ['integrations'] })
    setSearchParams({ tab: 'integrations' }, { replace: true })
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  // Its own key: Settings lists every page, the pickers only where posts can go.
  const query = useQuery({
    queryKey: ['social-accounts', workspaceId, 'all'],
    queryFn: () => socialAccountsApi.list(workspaceId, { includeAll: true }),
    enabled: !!workspaceId,
  })

  const reload = () => {
    queryClient.invalidateQueries({ queryKey: ['social-accounts', workspaceId] })
    queryClient.invalidateQueries({ queryKey: ['integrations', workspaceId] })
  }

  const run = async (action: () => Promise<void>, failure: string, success?: string) => {
    setBusy(true)
    try {
      await action()
      if (success) toast.success(success)
      reload()
    } catch (error) {
      toast.error(apiErrorMessage(error, failure))
    } finally {
      setBusy(false)
    }
  }

  const connect = (platform: SocialPlatform, accountType?: SocialAccount['account_type']) =>
    run(async () => {
      window.location.href = await socialAccountsApi.authorizeUrl(workspaceId, platform, accountType)
    }, `Could not start the ${PLATFORM_NAMES[platform]} connection.`)

  if (query.isError) {
    return (
      <Card>
        <CardContent className="flex items-center justify-between p-6">
          <p className="text-sm text-destructive">Your social accounts did not load.</p>
          <Button variant="outline" size="sm" onClick={() => query.refetch()}>Retry</Button>
        </CardContent>
      </Card>
    )
  }

  return (
    <section className="space-y-4" aria-labelledby="social-accounts-heading">
      <div>
        <h2 id="social-accounts-heading" className="text-lg font-semibold">Social accounts</h2>
        <p className="text-sm text-muted-foreground">
          Only you can post to your personal accounts. Workspace admins can also post as the company page chosen for
          each network.
        </p>
      </div>

      {PLATFORMS.map((platform) => {
        const name = PLATFORM_NAMES[platform.key]
        const accounts = query.data?.accounts.filter((a) => a.platform === platform.key) ?? []
        const configured = query.data?.configured[platform.key] ?? false
        const locked = platform.key === 'twitter' && xLocked
        const connections = Object.values(
          accounts.reduce<Record<string, SocialAccount[]>>((groups, account) => {
            ;(groups[account.integration_id] ||= []).push(account)
            return groups
          }, {})
        )

        return (
          <Card key={platform.key}>
            <CardContent className="space-y-4 p-6">
              <div className="flex flex-wrap items-start justify-between gap-4">
                <div className="flex min-w-0 flex-[1_1_16rem] items-start gap-4">
                  <div className={`flex h-12 w-12 flex-shrink-0 items-center justify-center rounded-lg bg-muted ${platform.color}`}>
                    <platform.icon className="h-6 w-6" />
                  </div>
                  <div className="min-w-0">
                    <h3 className="font-semibold">{name}</h3>
                    <p className="max-w-prose text-sm text-muted-foreground">
                      {locked && configured
                        ? `Posting to X is part of the Team plan.${accounts.length ? ' Your X accounts stay connected but will not post until you upgrade.' : ''}`
                        : platform.note}
                    </p>
                  </div>
                </div>
                <div className="flex flex-wrap items-center gap-2">
                  {query.isLoading ? null : locked && configured ? (
                    <Button size="sm" asChild>
                      <Link to={BILLING_PATH}>
                        <Lock className="mr-1.5 h-3.5 w-3.5" aria-hidden />
                        Upgrade to connect X
                      </Link>
                    </Button>
                  ) : configured ? (
                    platform.buttons.map((button) => (
                      <Button
                        key={button.label}
                        size="sm"
                        variant={accounts.length ? 'outline' : 'default'}
                        disabled={busy}
                        onClick={() => connect(platform.key, button.accountType)}
                      >
                        {button.label}
                      </Button>
                    ))
                  ) : (
                    <span className="text-sm text-muted-foreground">Not set up on this server yet</span>
                  )}
                </div>
              </div>

              <CompanyPagePicker
                platform={platform.key}
                accounts={accounts}
                needed={query.data?.companyPagesNeeded.includes(platform.key) ?? false}
                disabled={busy}
                onChange={(accountId) =>
                  run(
                    () => socialAccountsApi.setCompanyPage(workspaceId, platform.key, accountId),
                    'The company page did not change.',
                    `${name} company page updated.`
                  )
                }
              />

              {connections.map((group) => {
                const first = group[0]!
                // Company pages the workspace doesn't publish as stay out of sight; the picker above is where an admin changes the choice.
                const shown = group.filter((account) => account.destination)
                const hidden = group.length - shown.length
                return (
                  <div key={first.integration_id} className="rounded-md border">
                    <ul className="divide-y">
                      {shown.map((account) => (
                        <li key={account.id} className="flex flex-wrap items-center gap-3 p-3">
                          <Avatar className="h-8 w-8">
                            <AvatarImage src={account.avatar_url ?? undefined} alt="" />
                            <AvatarFallback className="text-xs">{getInitials(account.name)}</AvatarFallback>
                          </Avatar>
                          <div className="min-w-0 flex-1">
                            <p className="truncate text-sm font-medium">{account.name}</p>
                            <p className="truncate text-xs text-muted-foreground">
                              {account.handle ? `@${account.handle}` : null}
                              {account.handle && !account.mine ? ' · ' : null}
                              {!account.mine ? `Connected by ${account.owner.name}` : null}
                            </p>
                          </div>
                          {account.needs_reconnect && <Badge variant="destructive">Reconnect needed</Badge>}
                          {account.mine && (platform.key === 'twitter' || platform.key === 'instagram' || platform.key === 'threads' || platform.key === 'bluesky' || platform.key === 'youtube') ? (
                            <Select
                              value={account.account_type}
                              onValueChange={(value) =>
                                run(
                                  () => socialAccountsApi.setAccountType(workspaceId, account.id, value as SocialAccount['account_type']),
                                  'The account type did not change.'
                                )
                              }
                            >
                              <SelectTrigger className="w-32" aria-label={`Account type for ${account.name}`}>
                                <SelectValue />
                              </SelectTrigger>
                              <SelectContent>
                                <SelectItem value="personal">{accountKind({ ...account, account_type: 'personal' })}</SelectItem>
                                <SelectItem value="organization">Company</SelectItem>
                              </SelectContent>
                            </Select>
                          ) : (
                            <Badge variant="secondary">{accountKind(account)}</Badge>
                          )}
                        </li>
                      ))}
                    </ul>
                    {hidden > 0 && (
                      <p className={`${shown.length ? 'border-t ' : ''}px-3 py-2 text-xs text-muted-foreground`}>
                        {hidden === 1 ? '1 other company page on this connection is' : `${hidden} other company pages on this connection are`} not used by this workspace.
                      </p>
                    )}
                    <div className="flex justify-end gap-2 border-t bg-muted/30 p-2">
                      {platform.key === 'linkedin' && (
                        <Button
                          variant="ghost"
                          size="sm"
                          disabled={busy}
                          onClick={() =>
                            run(
                              () => socialAccountsApi.refresh(workspaceId, first.integration_id),
                              'Company pages did not refresh.',
                              'Company pages refreshed.'
                            )
                          }
                        >
                          <RefreshCw className="mr-1 h-3 w-3" /> Refresh company pages
                        </Button>
                      )}
                      <Button variant="ghost" size="sm" disabled={busy} onClick={() => setDisconnecting(group)}>
                        Disconnect
                      </Button>
                    </div>
                  </div>
                )
              })}

              {!query.isLoading && connections.length === 0 && (
                <p className="text-sm text-muted-foreground">No {name} accounts connected.</p>
              )}
            </CardContent>
          </Card>
        )
      })}

      <ConfirmDialog
        open={!!disconnecting}
        onOpenChange={(open) => !open && setDisconnecting(null)}
        title="Disconnect accounts"
        description={`Disconnect ${disconnecting?.map((a) => a.name).join(', ')}? Posts already scheduled for them will fail until reconnected.`}
        confirmLabel="Disconnect"
        loading={busy}
        onConfirm={() => {
          const target = disconnecting?.[0]
          if (!target) return
          run(() => socialAccountsApi.disconnect(workspaceId, target.integration_id), 'Disconnecting failed.', 'Disconnected.')
            .then(() => setDisconnecting(null))
        }}
      />
    </section>
  )
}
