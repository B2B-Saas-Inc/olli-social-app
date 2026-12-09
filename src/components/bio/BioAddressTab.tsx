import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Check, Copy, Loader2, Plus, RefreshCw, Trash2 } from 'lucide-react'
import toast from 'react-hot-toast'
import { bioPagesApi } from '@/api/bioPages'
import { shortLinksApi, type ShortLinkDomain } from '@/api/shortLinks'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { DOMAIN_STATUS, DomainRecords } from '@/components/shared/DomainRecords'
import { UpgradePrompt } from '@/components/shared/UpgradePrompt'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { useUpdateBioPage } from '@/hooks/useBioPage'
import { useFeatureEnabled } from '@/hooks/usePlanFeatures'
import { useWorkspace } from '@/hooks/useWorkspace'
import { addressFor, BIO_NETWORKS, handleProblem, type BioPage } from '@/lib/bioPages'
import { apiErrorMessage } from '@/utils/apiError'

const NETWORK_ADDRESSES = ['instagram', 'tiktok', 'linkedin', 'x', 'facebook', 'threads', 'youtube', 'bluesky']
const DEFAULT_DOMAIN = 'bio.ollisocial.com'

interface BioAddressTabProps {
  workspaceId: string
  page: BioPage
  domain: string | null
  canEdit: boolean
}

export function CopyButton({ text, label }: { text: string; label: string }) {
  const [copied, setCopied] = useState(false)
  return (
    <Button
      type="button"
      variant="outline"
      size="sm"
      aria-label={`Copy ${label}`}
      onClick={async () => {
        try {
          await navigator.clipboard.writeText(text)
          setCopied(true)
          setTimeout(() => setCopied(false), 1500)
        } catch {
          toast.error('Copy it by hand: select the address and press Ctrl+C.')
        }
      }}
    >
      {copied ? <Check className="mr-1.5 h-4 w-4" /> : <Copy className="mr-1.5 h-4 w-4" />}{copied ? 'Copied' : 'Copy'}
    </Button>
  )
}

export function BioAddressTab({ workspaceId, page, domain, canEdit }: BioAddressTabProps) {
  const { workspaceSlug, workspace } = useWorkspace()
  const customDomainAllowed = useFeatureEnabled(workspaceSlug, 'branded_short_links')
  const save = useUpdateBioPage(workspaceId, 'Saved.')
  const [handle, setHandle] = useState(page.handle)
  const [check, setCheck] = useState<{ available: boolean; message: string | null } | null>(null)
  const [checking, setChecking] = useState(false)
  const local = handleProblem(handle)
  const normalized = handle.trim().replace(/^@/, '').toLowerCase()
  const changed = normalized !== page.handle

  useEffect(() => {
    setCheck(null)
    if (!changed || local) return
    setChecking(true)
    const timer = setTimeout(() => {
      bioPagesApi.checkHandle(workspaceId, normalized)
        .then(setCheck)
        .catch(() => setCheck({ available: false, message: 'Could not check that just now.' }))
        .finally(() => setChecking(false))
    }, 400)
    return () => { clearTimeout(timer); setChecking(false) }
  }, [normalized, changed, local, workspaceId])

  const problem = changed ? local ?? (check && !check.available ? check.message : null) : null
  const ready = changed && !local && !!check?.available

  return (
    <div className="space-y-4">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Your address</CardTitle>
          <CardDescription>
            {page.custom_domain
              ? 'Your page lives at the root of your own domain.'
              : `Your page lives at ${domain ?? DEFAULT_DOMAIN}/${page.handle}.`}
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-4">
          {!page.custom_domain && (
            <form
              className="space-y-1.5"
              onSubmit={(event) => { event.preventDefault(); if (ready) save.mutate({ handle: normalized }) }}
            >
              <Label htmlFor="bio-handle">Handle</Label>
              <div className="flex gap-2">
                <div className="flex min-w-0 flex-1 items-center rounded-md border border-input bg-white px-3 text-sm focus-within:ring-2 focus-within:ring-ring">
                  <span className="shrink-0 text-muted-foreground">{domain ?? DEFAULT_DOMAIN}/</span>
                  <input
                    id="bio-handle"
                    value={handle}
                    disabled={!canEdit}
                    onChange={(e) => setHandle(e.target.value)}
                    aria-invalid={!!problem}
                    aria-describedby="bio-handle-help"
                    className="h-10 min-w-0 flex-1 bg-transparent px-1 outline-none"
                    spellCheck={false}
                    autoCapitalize="none"
                  />
                </div>
                {canEdit && (
                  <Button type="submit" disabled={!ready || checking || save.isPending}>
                    {(checking || save.isPending) && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}Change
                  </Button>
                )}
              </div>
              <p id="bio-handle-help" className={problem ? 'text-xs text-destructive' : 'text-xs text-muted-foreground'} aria-live="polite">
                {problem ?? (ready ? 'That handle is free.' : 'The old address keeps working for 30 days after you change it.')}
              </p>
            </form>
          )}
          {page.url && (
            <div className="flex items-center gap-2">
              <Input readOnly value={page.url} aria-label="Page address" onFocus={(e) => e.currentTarget.select()} />
              <CopyButton text={page.url} label="page address" />
            </div>
          )}
        </CardContent>
      </Card>

      {page.url && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">An address for each network</CardTitle>
            <CardDescription>
              Instagram and TikTok often hide where a visit came from. Put each network's own address in its bio and Olli can count them.
            </CardDescription>
          </CardHeader>
          <CardContent>
            <ul className="divide-y divide-border">
              {NETWORK_ADDRESSES.map((network) => {
                const address = addressFor(page, network) ?? ''
                return (
                  <li key={network} className="flex items-center justify-between gap-3 py-2">
                    <div className="min-w-0">
                      <p className="text-sm font-medium">{BIO_NETWORKS[network]}</p>
                      <p className="truncate text-xs text-muted-foreground">{address}</p>
                    </div>
                    <CopyButton text={address} label={`${BIO_NETWORKS[network]} address`} />
                  </li>
                )
              })}
            </ul>
          </CardContent>
        </Card>
      )}

      <BioDomainCard
        workspaceId={workspaceId}
        page={page}
        canEdit={canEdit}
        allowed={customDomainAllowed}
        currentPlan={workspace?.current_plan_name || 'free'}
        defaultDomain={domain ?? DEFAULT_DOMAIN}
        onUse={(id) => save.mutate({ short_link_domain_id: id })}
        using={save.isPending}
      />

      <Card>
        <CardContent className="flex items-center justify-between gap-4 p-4">
          <div>
            <p className="text-sm font-medium">Keep this page out of search results</p>
            <p className="text-xs text-muted-foreground">New Free pages stay out of search results for their first week either way.</p>
          </div>
          <Switch
            checked={page.noindex}
            disabled={!canEdit || save.isPending}
            onCheckedChange={(noindex) => save.mutate({ noindex })}
            aria-label="Keep this page out of search results"
          />
        </CardContent>
      </Card>
    </div>
  )
}

interface BioDomainCardProps {
  workspaceId: string
  page: BioPage
  canEdit: boolean
  allowed: boolean
  currentPlan: string
  defaultDomain: string
  onUse: (domainId: string | null) => void
  using: boolean
}

/**
 * A domain of the workspace's own for this page, such as bio.yourbrand.com. It is
 * set up here and kept apart from the short-link domain in Settings, Links: the
 * two have their own DNS records and their own list.
 */
function BioDomainCard({ workspaceId, page, canEdit, allowed, currentPlan, defaultDomain, onUse, using }: BioDomainCardProps) {
  const queryClient = useQueryClient()
  const [hostname, setHostname] = useState('')
  const [removing, setRemoving] = useState<ShortLinkDomain | null>(null)
  const key = ['short-link-domains', workspaceId, 'bio_page']
  const domains = useQuery({
    queryKey: key,
    queryFn: () => shortLinksApi.domains(workspaceId, 'bio_page'),
    enabled: !!workspaceId && allowed && canEdit,
    refetchInterval: (query) => (query.state.data?.some((d) => d.status.startsWith('pending')) ? 30_000 : false),
  })
  const refresh = () => {
    queryClient.invalidateQueries({ queryKey: key })
    queryClient.invalidateQueries({ queryKey: ['bio-page', workspaceId] })
  }
  const add = useMutation({
    mutationFn: () => shortLinksApi.addDomain(workspaceId, hostname, 'bio_page'),
    onSuccess: () => { setHostname(''); refresh() },
    onError: (error) => toast.error(apiErrorMessage(error, 'The domain was not added.')),
  })
  const check = useMutation({
    mutationFn: (id: string) => shortLinksApi.checkDomain(workspaceId, id),
    onSuccess: (domain) => { refresh(); if (domain.status === 'active') toast.success(`${domain.hostname} is ready.`) },
    onError: (error) => toast.error(apiErrorMessage(error, 'The check did not run.')),
  })
  const remove = useMutation({
    mutationFn: (id: string) => shortLinksApi.removeDomain(workspaceId, id),
    onSuccess: () => { setRemoving(null); refresh() },
    onError: (error) => toast.error(apiErrorMessage(error, 'The domain was not removed.')),
  })

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Your own domain</CardTitle>
        <CardDescription>
          Show this page at the root of a subdomain of yours, such as bio.yourbrand.com, instead of {defaultDomain}/{page.handle}.
          This is separate from the short-link domain in Settings, Links.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        {!allowed ? (
          <UpgradePrompt
            variant="inline"
            feature="branded_short_links"
            currentPlan={currentPlan}
            requiredPlan="team"
            message="Using your own domain for this page is part of the Team plan."
          />
        ) : !canEdit ? (
          <p className="text-sm text-muted-foreground">{page.custom_domain ? 'This page uses its own domain.' : `This page uses ${defaultDomain}.`} An admin can change it.</p>
        ) : domains.isLoading ? (
          <Loader2 className="h-4 w-4 animate-spin" aria-label="Loading domains" />
        ) : (
          <>
            {(domains.data ?? []).map((domain) => {
              const inUse = page.short_link_domain_id === domain.id
              return (
                <div key={domain.id} className="space-y-2 rounded-md border p-3">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className="font-mono text-sm">{domain.hostname}</span>
                    <Badge variant="secondary" className={DOMAIN_STATUS[domain.status].tone}>{DOMAIN_STATUS[domain.status].label}</Badge>
                    {inUse && <Badge>In use</Badge>}
                    <span className="ml-auto flex gap-1">
                      {domain.status === 'active' && !inUse && (
                        <Button size="sm" variant="outline" disabled={using} onClick={() => onUse(domain.id)}>Use for my page</Button>
                      )}
                      {domain.status === 'active' && inUse && (
                        <Button size="sm" variant="ghost" disabled={using} onClick={() => onUse(null)}>Use {defaultDomain}</Button>
                      )}
                      {domain.status !== 'active' && (
                        <Button size="sm" variant="outline" disabled={check.isPending} onClick={() => check.mutate(domain.id)}>
                          <RefreshCw className={`mr-1 h-3.5 w-3.5 ${check.isPending ? 'animate-spin' : ''}`} /> Check DNS
                        </Button>
                      )}
                      <Button size="icon" variant="ghost" aria-label={`Remove ${domain.hostname}`} onClick={() => setRemoving(domain)}>
                        <Trash2 className="h-4 w-4" />
                      </Button>
                    </span>
                  </div>
                  {domain.status !== 'active' && <DomainRecords domain={domain} />}
                </div>
              )
            })}
            <form className="flex gap-2" onSubmit={(e) => { e.preventDefault(); if (hostname.trim()) add.mutate() }}>
              <Input placeholder="bio.yourbrand.com" value={hostname} onChange={(e) => setHostname(e.target.value)} aria-label="Link in bio domain" />
              <Button type="submit" disabled={!hostname.trim() || add.isPending}>
                {add.isPending ? <Loader2 className="mr-1 h-4 w-4 animate-spin" /> : <Plus className="mr-1 h-4 w-4" />} Add domain
              </Button>
            </form>
            {page.custom_domain && (
              <p className="text-xs text-muted-foreground">{defaultDomain}/{page.handle} keeps sending visitors to your own domain, so nothing you already shared breaks.</p>
            )}
          </>
        )}
      </CardContent>
      <ConfirmDialog
        open={!!removing}
        onOpenChange={(open) => !open && setRemoving(null)}
        title={`Remove ${removing?.hostname}?`}
        description="Your page goes back to its Olli address. Links people already followed from this domain keep working."
        confirmLabel="Remove"
        onConfirm={() => removing && remove.mutate(removing.id)}
      />
    </Card>
  )
}
