import { useEffect, useMemo, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { PlayIcon } from '@olli-social/icons/react'
import type { Automation, AutomationInput, FieldMap } from '@/api/automations'
import { campaignsApi } from '@/api/campaigns'
import { composePromptsApi } from '@/api/composePrompts'
import { rssFeedsApi } from '@/api/rssFeeds'
import { socialAccountsApi } from '@/api/socialAccounts'
import { studioApi } from '@/api/studio'
import { AccountBadge } from '@/components/social/NetworkLogo'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { useFeatureEnabled, useModuleFlag } from '@/hooks/usePlanFeatures'
import { useWorkspace } from '@/hooks/useWorkspace'
import { cn } from '@/lib/utils'
import { NETWORK_NAMES, sentenceFor, shortDate } from '@/utils/automations'

export const BLANK: AutomationInput = {
  name: '',
  trigger_type: 'rss_item',
  rss_feed_id: null,
  field_map: {},
  studio_template_id: null,
  campaign_id: null,
  prompt_mode: 'rotate',
  social_account_ids: [],
  schedule_mode: 'next_open_slot',
  hold_for_approval: false,
  writer: 'campaign',
}

export const inputOf = (a: Automation): AutomationInput => ({
  name: a.name,
  trigger_type: a.trigger_type,
  rss_feed_id: a.rss_feed_id,
  field_map: a.field_map ?? {},
  studio_template_id: a.studio_template_id,
  campaign_id: a.campaign_id,
  prompt_mode: a.prompt_mode,
  social_account_ids: a.social_account_ids ?? [],
  schedule_mode: a.schedule_mode,
  hold_for_approval: a.hold_for_approval,
  writer: a.writer ?? 'campaign',
})

const selectClass = 'h-10 rounded-md border border-input bg-surface-raised px-3 text-sm text-text-primary'
const FIELDS = [
  { key: 'title', label: 'Title', hint: 'required' },
  { key: 'url', label: 'Link', hint: '' },
  { key: 'summary', label: 'Summary', hint: '' },
  { key: 'image_url', label: 'Image address', hint: '' },
] as const

function Step({ n, title, children }: { n: number; title: string; children: React.ReactNode }) {
  return (
    <section aria-labelledby={`step-${n}`} className="grid grid-cols-[2rem_1fr] gap-x-2 border-b border-border-default py-6 last:border-b-0">
      <span className="pt-0.5 text-sm text-text-tertiary" aria-hidden>{n}</span>
      <div className="min-w-0 space-y-3">
        <h3 id={`step-${n}`} className="font-semibold text-text-primary"><span className="sr-only">Step {n}: </span>{title}</h3>
        {children}
      </div>
    </section>
  )
}

interface Props {
  workspaceId: string
  automation: Automation | null
  isAdmin: boolean
  timeZone?: string
  saving: boolean
  testing: boolean
  /** Shown once, after create or a new secret. */
  secret: string | null
  onSave: (input: AutomationInput) => void
  onTest: () => void
  onRotate: () => void
  onDelete: () => void
}

export function AutomationForm({ workspaceId, automation, isAdmin, timeZone, saving, testing, secret, onSave, onTest, onRotate, onDelete }: Props) {
  const agentsOn = useModuleFlag('ai-agents')
  const [draft, setDraft] = useState<AutomationInput>(() => (automation ? inputOf(automation) : BLANK))
  useEffect(() => setDraft(automation ? inputOf(automation) : BLANK), [automation])
  const set = <K extends keyof AutomationInput>(key: K, value: AutomationInput[K]) => setDraft((d) => ({ ...d, [key]: value }))

  // Step 2 makes a Studio image; Studio is a plan feature.
  const { workspaceSlug } = useWorkspace()
  const studio = useFeatureEnabled(workspaceSlug, 'studio')

  const feeds = useQuery({ queryKey: ['rss-feeds', workspaceId], queryFn: () => rssFeedsApi.list(workspaceId), enabled: !!workspaceId })
  const templates = useQuery({ queryKey: ['studio-templates', workspaceId], queryFn: () => studioApi.list(workspaceId), enabled: !!workspaceId && studio })
  const campaigns = useQuery({
    queryKey: ['campaigns', workspaceId, 'automation-picker'],
    queryFn: () => campaignsApi.list(workspaceId, { per_page: 100 }),
    enabled: !!workspaceId,
  })
  const prompts = useQuery({
    queryKey: ['compose-prompts', workspaceId, draft.campaign_id],
    queryFn: () => composePromptsApi.list(workspaceId, { campaign_id: draft.campaign_id! }),
    enabled: !!workspaceId && !!draft.campaign_id,
  })
  const accounts = useQuery({ queryKey: ['social-accounts', workspaceId], queryFn: () => socialAccountsApi.list(workspaceId), enabled: !!workspaceId })
  const newest = useQuery({
    queryKey: ['studio-feed-items', workspaceId, draft.rss_feed_id],
    queryFn: () => studioApi.feedItems(workspaceId, draft.rss_feed_id),
    enabled: !!workspaceId && studio && draft.trigger_type === 'rss_item' && !!draft.rss_feed_id,
  })

  const destinations = (accounts.data?.accounts ?? []).filter((a) => a.destination)
  const readyTemplates = (templates.data?.templates ?? []).filter((t) => t.status === 'ready')
  const template = templates.data?.templates.find((t) => t.id === draft.studio_template_id)
  const feed = feeds.data?.find((f) => f.id === draft.rss_feed_id)
  const campaign = campaigns.data?.campaigns.find((c) => c.id === draft.campaign_id)
  // The list holds the workspace's general prompts too; the automation uses the campaign's own.
  const campaignPrompts = prompts.data?.filter((p) => p.campaign_id === draft.campaign_id)
  const promptCount = draft.campaign_id ? campaignPrompts?.length ?? automation?.prompt_count ?? 0 : 0
  const latest = newest.data?.[0]

  const dirty = !automation || JSON.stringify(inputOf(automation)) !== JSON.stringify(draft)
  // The server's sentence until something changes; then the form's own.
  const sentence = useMemo(() => !dirty && automation ? automation.summary : sentenceFor({
    trigger_type: draft.trigger_type,
    feedName: feed?.name || feed?.url || automation?.rss_feed_name,
    templateName: template?.name ?? automation?.studio_template_name,
    campaignTitle: campaign?.title ?? automation?.campaign_title,
    promptCount,
    prompt_mode: draft.prompt_mode,
    platforms: destinations.filter((a) => draft.social_account_ids.includes(a.id)).map((a) => a.platform),
    schedule_mode: draft.schedule_mode,
    hold_for_approval: draft.hold_for_approval,
    writer: draft.writer,
  }), [dirty, draft, feed, template, campaign, promptCount, destinations, automation])

  const readOnly = !isAdmin
  // Agents never publish: a post they write always waits for an admin.
  const agentsWrite = agentsOn && draft.writer === 'agents'
  const holds = draft.hold_for_approval || agentsWrite
  const toggleAccount = (id: string, on: boolean) =>
    set('social_account_ids', on ? [...draft.social_account_ids, id] : draft.social_account_ids.filter((x) => x !== id))
  const setField = (key: keyof FieldMap, value: string) => set('field_map', { ...draft.field_map, [key]: value })

  return (
    <form
      aria-label={automation ? `Edit ${automation.name}` : 'New automation'}
      onSubmit={(e) => { e.preventDefault(); onSave(draft) }}
    >
      <fieldset disabled={readOnly} className="min-w-0">
        <div className="space-y-2 border-b border-border-default pb-4">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <Label htmlFor="automation-name" className="sr-only">Name</Label>
            <Input id="automation-name" value={draft.name} maxLength={80} placeholder="Name this automation"
              className="h-auto min-w-[12rem] flex-1 border-transparent bg-transparent px-0 py-1 text-xl font-semibold shadow-none hover:border-input focus-visible:border-input focus-visible:px-2"
              onChange={(e) => set('name', e.target.value)} />
            {isAdmin && (
              <div className="flex items-center gap-2">
                {automation && (
                  <Button type="button" variant="outline" onClick={onTest} disabled={testing || dirty || automation.problems.length > 0}
                    title={dirty ? 'Save first' : automation.problems[0]}>
                    <PlayIcon size={16} aria-hidden />
                    {draft.trigger_type === 'webhook' ? 'Test with a sample' : 'Test with the newest item'}
                  </Button>
                )}
                <Button type="submit" disabled={saving || !dirty || !draft.name.trim()}>Save</Button>
              </div>
            )}
          </div>
          <p className="text-sm text-text-secondary" aria-live="polite">{sentence}</p>
        </div>

        <Step n={1} title="When">
          <div className="flex flex-wrap gap-2">
            <Label htmlFor="trigger" className="sr-only">Trigger</Label>
            <select id="trigger" className={selectClass} value={draft.trigger_type}
              onChange={(e) => set('trigger_type', e.target.value as AutomationInput['trigger_type'])}>
              <option value="rss_item">a new item appears in an RSS feed</option>
              <option value="webhook">a webhook arrives</option>
            </select>
            {draft.trigger_type === 'rss_item' && (
              <>
                <Label htmlFor="feed" className="sr-only">RSS feed</Label>
                <select id="feed" className={selectClass} value={draft.rss_feed_id ?? ''} onChange={(e) => set('rss_feed_id', e.target.value || null)}>
                  <option value="">Choose a feed</option>
                  {feeds.data?.map((f) => <option key={f.id} value={f.id}>{f.name || f.url}</option>)}
                </select>
              </>
            )}
          </div>
          {draft.trigger_type === 'rss_item' ? (
            <p className="text-sm text-text-secondary">
              Checked every hour.{latest ? ` Newest item: ${latest.title ?? latest.link}${latest.published_at ? `, ${shortDate(latest.published_at, timeZone)}` : ''}.` : ''}
              {feeds.data?.length === 0 && ' Add a feed in Settings, RSS feeds.'}
            </p>
          ) : (
            <WebhookDetails automation={automation} secret={secret} isAdmin={isAdmin} onRotate={onRotate}
              fieldMap={draft.field_map} onField={setField} />
          )}
        </Step>

        <Step n={2} title="Make an image">
          <div className="flex flex-wrap items-start gap-4">
            <div className="min-w-0 flex-1 space-y-2">
              <div className="flex flex-wrap items-center gap-2">
                <Label htmlFor="template" className="font-normal text-text-secondary">from the Studio template</Label>
                <select id="template" className={selectClass} value={draft.studio_template_id ?? ''} onChange={(e) => set('studio_template_id', e.target.value || null)}>
                  <option value="">Choose a template</option>
                  {readyTemplates.map((t) => <option key={t.id} value={t.id}>{t.name}</option>)}
                </select>
              </div>
              <p className="text-sm text-text-secondary">
                {studio
                  ? "The template's words and picture come from the item, as Studio fills them from an RSS item."
                  : <>This workspace's plan does not include Studio, which makes the image. <Link to="/billing" className="text-text-link underline-offset-4 hover:underline">See plans</Link></>}
              </p>
            </div>
            {template?.thumbnail_url && (
              <figure className="w-56 shrink-0">
                <img src={template.thumbnail_url} alt={`The ${template.name} template`} className="block h-auto w-full rounded-lg" />
                <figcaption className="mt-1.5 text-xs text-text-secondary">The template it fills</figcaption>
              </figure>
            )}
          </div>
        </Step>

        <Step n={3} title="Write the post">
          <div className="flex flex-wrap items-center gap-2">
            <Label htmlFor="campaign" className="font-normal text-text-secondary">from the campaign</Label>
            <select id="campaign" className={selectClass} value={draft.campaign_id ?? ''} onChange={(e) => set('campaign_id', e.target.value || null)}>
              <option value="">Choose a campaign</option>
              {campaigns.data?.campaigns.map((c) => <option key={c.id} value={c.id}>{c.title}</option>)}
            </select>
            {agentsOn && (
              <>
                <Label htmlFor="writer" className="font-normal text-text-secondary">written by</Label>
                <select id="writer" className={selectClass} value={draft.writer}
                  onChange={(e) => set('writer', e.target.value as AutomationInput['writer'])}>
                  <option value="campaign">its prompts</option>
                  <option value="agents">Olli's writer agents</option>
                </select>
              </>
            )}
            {promptCount > 1 && !agentsWrite && (
              <>
                <Label htmlFor="prompt-mode" className="font-normal text-text-secondary">using</Label>
                <select id="prompt-mode" className={selectClass} value={draft.prompt_mode}
                  onChange={(e) => set('prompt_mode', e.target.value as AutomationInput['prompt_mode'])}>
                  <option value="rotate">each of its {promptCount} prompts in turn</option>
                  <option value="first">its first prompt only</option>
                </select>
              </>
            )}
          </div>
          {agentsWrite ? (
            <p className="text-sm text-text-secondary">
              The agents write for the first LinkedIn or X account in step 5, in your voice, from the item and the
              campaign. Every post they write waits in Drafts for an admin's approval.
            </p>
          ) : (
          <p className="text-sm text-text-secondary">
            {draft.campaign_id && promptCount === 0 && !prompts.isLoading
              ? 'This campaign has no prompts, so the post is written from the campaign alone. '
              : ''}
            The prompt is given the item's title, link and summary.
          </p>
          )}
        </Step>

        <Step n={4} title="Attach the image">
          <p className="text-sm text-text-secondary">The image from step 2 is added to the post and saved to Library.</p>
        </Step>

        <Step n={5} title="Schedule it">
          <fieldset className="space-y-2">
            <legend className="mb-2 text-sm text-text-secondary">to these accounts</legend>
            {destinations.length === 0 && <p className="text-sm text-text-secondary">Connect an account in Settings, Integrations.</p>}
            <div className="grid gap-x-6 gap-y-2 sm:grid-cols-2">
              {destinations.map((a) => (
                <label key={a.id} className="flex items-center gap-2 text-sm">
                  <Checkbox checked={draft.social_account_ids.includes(a.id)} onCheckedChange={(v) => toggleAccount(a.id, v === true)} />
                  <AccountBadge platform={a.platform} name={a.name} avatarUrl={a.avatar_url} />
                  <span className="text-text-primary">{NETWORK_NAMES[a.platform] ?? a.platform}</span>
                  <span className="truncate text-text-secondary">{a.name}</span>
                </label>
              ))}
            </div>
          </fieldset>
          <div className="flex flex-wrap items-center gap-2">
            <Label htmlFor="schedule" className="font-normal text-text-secondary">at</Label>
            <select id="schedule" className={selectClass} value={draft.schedule_mode} disabled={holds || readOnly}
              onChange={(e) => set('schedule_mode', e.target.value as AutomationInput['schedule_mode'])}>
              <option value="next_open_slot">the next open slot on the calendar</option>
              <option value="next_weekday_9am">9:00 AM the next weekday</option>
              <option value="immediately">once it is written</option>
            </select>
          </div>
          <label className="flex items-start gap-2 text-sm">
            <Checkbox className="mt-0.5" checked={holds} disabled={agentsWrite} onCheckedChange={(v) => set('hold_for_approval', v === true)} />
            <span>
              <span className="text-text-primary">Hold for approval</span>
              <span className="block text-text-secondary">The post waits in Drafts until an admin approves it, then goes out at the planned time.</span>
            </span>
          </label>
        </Step>
      </fieldset>

      {automation && automation.problems.length > 0 && (
        <div role="note" className="mt-2 rounded-lg border border-border-default p-4 text-sm">
          <p className="font-medium text-text-primary">Before it can be turned on</p>
          <ul className="mt-1 list-disc pl-5 text-text-secondary">
            {automation.problems.map((p) => <li key={p}>{p}</li>)}
          </ul>
        </div>
      )}

      {isAdmin && automation && (
        <div className="mt-6">
          <Button type="button" variant="ghost" className="px-0 text-text-secondary hover:text-text-primary" onClick={onDelete}>
            Delete this automation
          </Button>
        </div>
      )}
    </form>
  )
}

function WebhookDetails({ automation, secret, isAdmin, onRotate, fieldMap, onField }: {
  automation: Automation | null
  secret: string | null
  isAdmin: boolean
  onRotate: () => void
  fieldMap: FieldMap
  onField: (key: keyof FieldMap, value: string) => void
}) {
  const [copied, setCopied] = useState<string | null>(null)
  const copy = async (label: string, text: string) => {
    await navigator.clipboard?.writeText(text)
    setCopied(label)
  }

  return (
    <div className="space-y-4 text-sm">
      {automation?.webhook_url ? (
        <div className="space-y-1.5">
          <p className="text-text-secondary">Send a signed JSON POST to</p>
          <div className="flex flex-wrap items-center gap-2">
            <code className="break-all rounded-md bg-fill-ghost-neutral-hover px-2 py-1 text-text-primary">{automation.webhook_url}</code>
            <Button type="button" variant="outline" size="sm" onClick={() => copy('address', automation.webhook_url!)}>Copy</Button>
          </div>
        </div>
      ) : (
        <p className="text-text-secondary">Save to get the webhook address and its signing secret.</p>
      )}

      {secret && (
        <div role="status" className="space-y-1.5 rounded-lg border border-border-brand-subtle bg-fill-brand-subtle p-3">
          <p className="font-medium text-text-primary">Signing secret: copy it now. It is shown only once.</p>
          <div className="flex flex-wrap items-center gap-2">
            <code className="break-all text-text-primary">{secret}</code>
            <Button type="button" variant="outline" size="sm" onClick={() => copy('secret', secret)}>Copy</Button>
          </div>
        </div>
      )}
      {automation?.webhook_url && isAdmin && (
        <p className="text-text-secondary">
          {automation.has_secret ? 'A signing secret is set. ' : 'There is no signing secret. '}
          <Button type="button" variant="link" className="h-auto p-0" onClick={onRotate}>
            {automation.has_secret ? 'Make a new secret' : 'Create a secret'}
          </Button>
          {automation.has_secret && ' (the old one stops working at once).'}
        </p>
      )}
      <p className="text-text-secondary">
        Sign each request with the header X-Olli-Signature: t=unix time, v1=hex HMAC-SHA256 of the time, a dot and the body.
        Requests older than 5 minutes are refused.
      </p>

      <fieldset className="space-y-2">
        <legend className="mb-1 text-text-secondary">Read these fields from the body</legend>
        <div className="grid gap-2 sm:grid-cols-2">
          {FIELDS.map((f) => (
            <div key={f.key} className="flex items-center gap-2">
              <Label htmlFor={`field-${f.key}`} className={cn('w-28 shrink-0 font-normal')}>
                {f.label}{f.hint && <span className="text-text-tertiary"> ({f.hint})</span>}
              </Label>
              <Input id={`field-${f.key}`} value={fieldMap[f.key] ?? ''} placeholder={f.key} maxLength={64}
                onChange={(e) => onField(f.key, e.target.value)} />
            </div>
          ))}
        </div>
      </fieldset>
      {copied && <p className="sr-only" role="status">Copied the {copied}.</p>}
    </div>
  )
}
