import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Check, Copy, Loader2 } from 'lucide-react'
import toast from 'react-hot-toast'
import { bioPagesApi } from '@/api/bioPages'
import { shortLinksApi } from '@/api/shortLinks'
import { UpgradePrompt } from '@/components/shared/UpgradePrompt'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Switch } from '@/components/ui/switch'
import { useUpdateBioPage } from '@/hooks/useBioPage'
import { useFeatureEnabled } from '@/hooks/usePlanFeatures'
import { useWorkspace } from '@/hooks/useWorkspace'
import { addressFor, BIO_NETWORKS, handleProblem, type BioPage } from '@/lib/bioPages'

const NETWORK_ADDRESSES = ['instagram', 'tiktok', 'linkedin', 'x', 'facebook', 'threads', 'youtube', 'bluesky']
const OLLI_DOMAIN = 'Olli Social address'

interface BioAddressTabProps {
  workspaceId: string
  page: BioPage
  domain: string | null
  canEdit: boolean
}

function CopyButton({ text, label }: { text: string; label: string }) {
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

  const domains = useQuery({
    queryKey: ['short-link-domains', workspaceId],
    queryFn: () => shortLinksApi.domains(workspaceId),
    enabled: !!workspaceId && customDomainAllowed,
  })
  const active = (domains.data ?? []).filter((d) => d.status === 'active')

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
              : `Your page lives at ${domain ?? 'the Olli page domain'}/${page.handle}.`}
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
                  <span className="shrink-0 text-muted-foreground">{domain ?? 'olli.social'}/</span>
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

      <Card>
        <CardHeader>
          <CardTitle className="text-base">Your own domain</CardTitle>
          <CardDescription>Show the page at the root of the short-link domain you set up in Settings, such as go.yourbrand.com.</CardDescription>
        </CardHeader>
        <CardContent>
          {!customDomainAllowed ? (
            <UpgradePrompt
              variant="inline"
              feature="branded_short_links"
              currentPlan={workspace?.current_plan_name || 'free'}
              requiredPlan="team"
              message="Using your own domain for this page is part of the Team plan."
            />
          ) : domains.isLoading ? (
            <Loader2 className="h-4 w-4 animate-spin" aria-label="Loading domains" />
          ) : active.length === 0 ? (
            <p className="text-sm text-muted-foreground">Add and verify a domain in Settings, Links first. Then it appears here.</p>
          ) : (
            <div className="space-y-1.5">
              <Label htmlFor="bio-domain">Domain</Label>
              <Select
                value={page.short_link_domain_id ?? 'olli'}
                disabled={!canEdit || save.isPending}
                onValueChange={(value) => save.mutate({ short_link_domain_id: value === 'olli' ? null : value })}
              >
                <SelectTrigger id="bio-domain"><SelectValue /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="olli">{OLLI_DOMAIN}</SelectItem>
                  {active.map((d) => <SelectItem key={d.id} value={d.id}>{d.hostname}</SelectItem>)}
                </SelectContent>
              </Select>
              <p className="text-xs text-muted-foreground">Your Olli address keeps sending visitors to the new one, so nothing you already shared breaks.</p>
            </div>
          )}
        </CardContent>
      </Card>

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
