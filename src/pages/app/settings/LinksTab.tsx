import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { Braces, Copy, Loader2, Plus, RefreshCw, Trash2 } from 'lucide-react'
import { shortLinksApi, type ShortLinkDomain } from '@/api/shortLinks'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { UpgradePrompt } from '@/components/shared/UpgradePrompt'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Checkbox } from '@/components/ui/checkbox'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/components/ui/dropdown-menu'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { rememberShortLinkSettings, taggedUrl, UTM_PARAMETERS, type ShortLinkSettings, type UtmParameter, type UtmSetting } from '@/lib/shortLinks'
import { apiErrorMessage } from '@/utils/apiError'

const PARAMETER_HINTS: Record<UtmParameter, string> = {
  utm_source: 'Who sent the visit, such as meta or linkedin',
  utm_medium: 'The kind of traffic, such as social',
  utm_campaign: 'The campaign',
  utm_term: 'A keyword',
  utm_content: 'Which post, to tell posts apart',
  utm_marketing_tactic: 'The tactic, such as organic or prospecting',
  utm_source_platform: 'The network, such as instagram or threads',
  utm_creative_format: 'The format, such as video or carousel',
  utm_id: 'A campaign id your analytics tool uses',
}

const SAMPLE = { network: 'instagram', network_company: 'meta', account: 'Acme', campaign: 'Spring launch', post_id: '0f8fad5b', author: 'jane', publish_date: '2026-12-09', workspace: 'acme' }

export function LinksTab() {
  const { workspace } = useWorkspace()
  const { isAdmin } = useRole()
  const workspaceId = workspace?.id ?? ''
  const queryClient = useQueryClient()
  const settings = useQuery({
    queryKey: ['short-link-settings', workspaceId],
    queryFn: () => shortLinksApi.settings(workspaceId),
    enabled: !!workspaceId,
  })
  const save = useMutation({
    mutationFn: (input: Parameters<typeof shortLinksApi.updateSettings>[1]) => shortLinksApi.updateSettings(workspaceId, input),
    onSuccess: (data) => {
      rememberShortLinkSettings(data)
      queryClient.setQueryData(['short-link-settings', workspaceId], data)
      toast.success('Link settings saved.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The settings were not saved.')),
  })

  if (settings.isLoading || !settings.data) return <LoadingSpinner />
  const data = settings.data

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Short links</CardTitle>
          <CardDescription>
            Links in posts go out as short links that add your UTM values and count clicks: when, from which network and from which site.
            Olli keeps no visitor addresses or browsers.
          </CardDescription>
        </CardHeader>
        <CardContent>
          {data.enabled ? (
            <label className="flex items-center justify-between gap-4 text-sm">
              <span>
                Shorten links in new posts
                <span className="block text-xs text-muted-foreground">Links go out as {data.host} links. Anyone can turn this off for one post or one link in Compose.</span>
              </span>
              <Switch checked={data.shorten_by_default} disabled={!isAdmin || save.isPending} onCheckedChange={(on) => save.mutate({ shorten_by_default: on })} aria-label="Shorten links in new posts" />
            </label>
          ) : (
            <p className="text-sm text-muted-foreground">Short links aren’t switched on for Olli yet. Posts keep their links as written.</p>
          )}
        </CardContent>
      </Card>

      <UtmCard settings={data} editable={isAdmin} saving={save.isPending} onSave={(utm) => save.mutate({ utm })} />
      <DomainsCard workspaceId={workspaceId} settings={data} editable={isAdmin} currentPlan={workspace?.current_plan_name || 'free'}
        onChoose={(domainId) => save.mutate({ domain_id: domainId })} />
    </div>
  )
}

function UtmCard({ settings, editable, saving, onSave }: { settings: ShortLinkSettings; editable: boolean; saving: boolean; onSave: (utm: Record<UtmParameter, UtmSetting>) => void }) {
  const [utm, setUtm] = useState(settings.utm)
  useEffect(() => setUtm(settings.utm), [settings.utm])
  const changed = JSON.stringify(utm) !== JSON.stringify(settings.utm)
  const change = (name: UtmParameter, patch: Partial<UtmSetting>) => setUtm((current) => ({ ...current, [name]: { ...current[name], ...patch } }))

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">UTM parameters</CardTitle>
        <CardDescription>
          Each short link adds these to where it goes. Type a fixed value, or insert a field that each post fills in.
          A value already in the link is kept unless you tick Replace. Leave a parameter empty to leave it out.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-3">
        {UTM_PARAMETERS.map((name) => (
          <div key={name} className="grid gap-2 sm:grid-cols-[13rem_1fr_auto] sm:items-center">
            <Label htmlFor={`utm-${name}`} className="font-mono text-xs">
              {name}
              <span className="block font-sans text-[11px] font-normal text-muted-foreground">{PARAMETER_HINTS[name]}</span>
            </Label>
            <div className="flex gap-1">
              <Input id={`utm-${name}`} value={utm[name].value} disabled={!editable} maxLength={200} onChange={(e) => change(name, { value: e.target.value })} className="font-mono text-xs" />
              {editable && (
                <DropdownMenu>
                  <DropdownMenuTrigger asChild>
                    <Button variant="outline" size="icon" aria-label={`Insert a field into ${name}`}><Braces className="h-4 w-4" /></Button>
                  </DropdownMenuTrigger>
                  <DropdownMenuContent align="end" className="max-w-xs">
                    {Object.entries(settings.utm_fields).map(([field, description]) => (
                      <DropdownMenuItem key={field} onSelect={() => change(name, { value: `${utm[name].value}{${field}}` })} className="flex-col items-start">
                        <span className="font-mono text-xs">{`{${field}}`}</span>
                        <span className="text-[11px] text-muted-foreground">{description}</span>
                      </DropdownMenuItem>
                    ))}
                  </DropdownMenuContent>
                </DropdownMenu>
              )}
            </div>
            <label className="flex items-center gap-1.5 text-xs">
              <Checkbox checked={utm[name].override} disabled={!editable} onCheckedChange={(on) => change(name, { override: on === true })} />
              Replace
            </label>
          </div>
        ))}
        <div className="rounded-md bg-muted/40 p-2.5 text-xs">
          <span className="font-medium">Example, an Instagram post linking to example.com/page:</span>
          <code className="mt-1 block break-all text-muted-foreground">{taggedUrl('https://example.com/page', utm, SAMPLE)}</code>
        </div>
        {editable && (
          <div className="flex justify-end gap-2">
            <Button variant="ghost" size="sm" disabled={!changed || saving} onClick={() => setUtm(settings.utm)}>Undo changes</Button>
            <Button size="sm" disabled={!changed || saving} onClick={() => onSave(utm)}>{saving && <Loader2 className="mr-1 h-3.5 w-3.5 animate-spin" />}Save UTM values</Button>
          </div>
        )}
      </CardContent>
    </Card>
  )
}

const STATUS: Record<ShortLinkDomain['status'], { label: string; tone: string }> = {
  pending_dns: { label: 'Waiting for DNS', tone: 'bg-amber-100 text-amber-800' },
  pending_certificate: { label: 'Issuing certificate', tone: 'bg-sky-100 text-sky-800' },
  active: { label: 'Ready', tone: 'bg-green-100 text-green-700' },
  failed: { label: 'Not found', tone: 'bg-red-100 text-red-700' },
  retired: { label: 'Removed', tone: '' },
}

function DomainsCard({ workspaceId, settings, editable, currentPlan, onChoose }: {
  workspaceId: string; settings: ShortLinkSettings; editable: boolean; currentPlan: string; onChoose: (domainId: string | null) => void
}) {
  const queryClient = useQueryClient()
  const [hostname, setHostname] = useState('')
  const [removing, setRemoving] = useState<ShortLinkDomain | null>(null)
  const allowed = settings.branded_domains_allowed && settings.enabled
  const domains = useQuery({
    queryKey: ['short-link-domains', workspaceId],
    queryFn: () => shortLinksApi.domains(workspaceId),
    enabled: allowed && editable,
    refetchInterval: (query) => (query.state.data?.some((d) => d.status.startsWith('pending')) ? 30_000 : false),
  })
  const refresh = () => {
    queryClient.invalidateQueries({ queryKey: ['short-link-domains', workspaceId] })
    queryClient.invalidateQueries({ queryKey: ['short-link-settings', workspaceId] })
  }
  const add = useMutation({
    mutationFn: () => shortLinksApi.addDomain(workspaceId, hostname),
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
        <CardTitle className="text-base">Your own short domain</CardTitle>
        <CardDescription>Send short links from a subdomain of yours, such as go.yourbrand.com, instead of {settings.default_host ?? 'Olli’s domain'}.</CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        {!settings.enabled ? (
          <p className="text-sm text-muted-foreground">Available once short links are switched on.</p>
        ) : !settings.branded_domains_allowed ? (
          <div className="flex justify-center">
            <UpgradePrompt variant="inline" feature="branded_short_links" currentPlan={currentPlan} requiredPlan="team"
              message="Your own short-link domain is part of the Team plan. Links already sent keep working if you change plans." />
          </div>
        ) : !editable ? (
          <p className="text-sm text-muted-foreground">Short links go out as {settings.host} links. An admin can change the domain.</p>
        ) : domains.isLoading ? <LoadingSpinner /> : (
          <>
            {(domains.data ?? []).map((domain) => (
              <div key={domain.id} className="space-y-2 rounded-md border p-3">
                <div className="flex flex-wrap items-center gap-2">
                  <span className="font-mono text-sm">{domain.hostname}</span>
                  <Badge variant="secondary" className={STATUS[domain.status].tone}>{STATUS[domain.status].label}</Badge>
                  {settings.domain_id === domain.id && <Badge>In use</Badge>}
                  <span className="ml-auto flex gap-1">
                    {domain.status === 'active' && settings.domain_id !== domain.id && <Button size="sm" variant="outline" onClick={() => onChoose(domain.id)}>Use for short links</Button>}
                    {domain.status === 'active' && settings.domain_id === domain.id && <Button size="sm" variant="ghost" onClick={() => onChoose(null)}>Use {settings.default_host}</Button>}
                    {domain.status !== 'active' && (
                      <Button size="sm" variant="outline" disabled={check.isPending} onClick={() => check.mutate(domain.id)}>
                        <RefreshCw className={`mr-1 h-3.5 w-3.5 ${check.isPending ? 'animate-spin' : ''}`} /> Check DNS
                      </Button>
                    )}
                    <Button size="icon" variant="ghost" aria-label={`Remove ${domain.hostname}`} onClick={() => setRemoving(domain)}><Trash2 className="h-4 w-4" /></Button>
                  </span>
                </div>
                {domain.status !== 'active' && (
                  <>
                    <p className="text-xs text-muted-foreground">Add these records where your DNS is managed. Olli checks every 10 minutes and issues the certificate once both are found.</p>
                    <table className="w-full text-xs">
                      <thead><tr className="text-left text-muted-foreground"><th className="pr-2 font-medium">Type</th><th className="pr-2 font-medium">Name</th><th className="font-medium">Value</th></tr></thead>
                      <tbody>
                        {domain.records.map((record) => (
                          <tr key={record.type} className="align-top">
                            <td className="pr-2 py-1 font-mono">{record.type}</td>
                            <td className="pr-2 py-1 font-mono break-all">{record.name}</td>
                            <td className="py-1 font-mono break-all">
                              {record.value}
                              <Button size="icon" variant="ghost" className="ml-1 h-5 w-5" aria-label={`Copy the ${record.type} value`}
                                onClick={() => navigator.clipboard.writeText(record.value).then(() => toast.success('Copied.'))}>
                                <Copy className="h-3 w-3" />
                              </Button>
                            </td>
                          </tr>
                        ))}
                      </tbody>
                    </table>
                    {domain.last_error && <p className="text-xs text-muted-foreground">{domain.last_error}</p>}
                  </>
                )}
              </div>
            ))}
            <form className="flex gap-2" onSubmit={(e) => { e.preventDefault(); if (hostname.trim()) add.mutate() }}>
              <Input placeholder="go.yourbrand.com" value={hostname} onChange={(e) => setHostname(e.target.value)} aria-label="Short-link domain" />
              <Button type="submit" disabled={!hostname.trim() || add.isPending}><Plus className="mr-1 h-4 w-4" /> Add domain</Button>
            </form>
          </>
        )}
      </CardContent>
      <ConfirmDialog
        open={!!removing}
        onOpenChange={(open) => !open && setRemoving(null)}
        title={`Remove ${removing?.hostname}?`}
        description="New posts stop using it. Links that posts already sent keep working."
        confirmLabel="Remove"
        onConfirm={() => removing && remove.mutate(removing.id)}
      />
    </Card>
  )
}
