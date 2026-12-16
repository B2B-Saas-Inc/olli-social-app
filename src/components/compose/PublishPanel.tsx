import { useEffect, useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient, type UseQueryResult } from '@tanstack/react-query'
import { CalendarClockIcon, SendIcon } from '@olli-social/icons/react'
import toast from 'react-hot-toast'
import { integrationsApi } from '@/api/integrations'
import { Textarea } from '@/components/ui/textarea'
import { socialAccountsApi, type EngagementInput, type SocialAccountsResponse } from '@/api/socialAccounts'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { filesOf, youtubeProblems, problemsFor, resolvePost, toMediaItems, toSentVersions, type ComposerState } from '@/lib/composer'
import { renderMentions } from '@/lib/mentions'
import { knownShortLinkSettings, unknownFields, type LinkChoice } from '@/lib/shortLinks'
import { PLATFORM_NAMES, PLATFORM_TEXT_LIMITS, accountKind, fromLocalInput, selectionProblem, toLocalInput } from '@/lib/social'
import type { SocialAccount, SocialPlatform } from '@/types'
import { mediaNeed, textFit } from '@/utils/composeFit'
import { counted } from '@/utils/tabSentences'
import { cn } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { BILLING_PATH } from '@/utils/subscription'
import { NextSlotField, WindowNotice } from '@/components/posting/NextSlotField'
import { useWindowNotice } from '@/hooks/usePostingWindows'

interface Props {
  workspaceId: string
  state: ComposerState
  accountsQuery: UseQueryResult<SocialAccountsResponse>
  campaignId: string | null
  /** The plan leaves X out: X accounts show but cannot be chosen. */
  xLocked?: boolean
  /** The plan adds a closing line to every post. */
  signoff?: boolean
  onPublished: (scheduled: boolean, platforms: string[]) => void
  onLinksChange?: (links: LinkChoice) => void
  /** An open slot picked on the Calendar (spec 8.2): its time and its window's networks. */
  slot?: { at: string; networks: string[] } | null
  /** "company" from a next action (spec 9.3): the organization accounts are picked. */
  preselect?: 'company' | null
}

/** How one account's post will go out: a single post or a thread. */
function shape(state: ComposerState, account: SocialAccount): string {
  const count = resolvePost(state, account.platform).posts.length
  return count > 1 ? `thread of ${count}` : '1 post'
}

export function PublishPanel({ workspaceId, state, accountsQuery: query, campaignId, xLocked = false, signoff = false, onPublished, onLinksChange, slot = null, preselect = null }: Props) {
  const queryClient = useQueryClient()
  // Drafts are scheduled here, opened with ?draft= (spec 5.4).
  const fromDraft = useSearchParams()[0].has('draft')
  const [selected, setSelected] = useState<string[]>([])
  const [mode, setMode] = useState<'now' | 'later' | null>(null)
  const [scheduledAt, setScheduledAt] = useState(slot ? toLocalInput(slot.at) : '')

  const [engagements, setEngagements] = useState<EngagementInput[]>([])
  const shortLinks = knownShortLinkSettings()
  const accounts = query.data?.accounts ?? []
  const planLocked = (account: SocialAccount) => xLocked && account.platform === 'twitter'
  const unusable = (account: SocialAccount) => account.needs_reconnect || planLocked(account)
  const eligible = accounts.filter(account => !unusable(account))
  // A slot from the Calendar picks the accounts on its window's networks, once they load.
  const [slotApplied, setSlotApplied] = useState(false)
  useEffect(() => {
    if (!slot || slotApplied || !query.data) return
    setSelected(eligible.filter((a) => slot.networks.includes(a.platform)).map((a) => a.id))
    setSlotApplied(true)
  }, [slot, slotApplied, query.data]) // eslint-disable-line react-hooks/exhaustive-deps
  // "Write a company post" picks the company pages, once they load.
  const [preselectApplied, setPreselectApplied] = useState(false)
  useEffect(() => {
    if (preselect !== 'company' || slot || preselectApplied || !query.data) return
    setSelected(eligible.filter((a) => a.account_type === 'organization').map((a) => a.id))
    setPreselectApplied(true)
  }, [preselect, slot, preselectApplied, query.data]) // eslint-disable-line react-hooks/exhaustive-deps
  const slack = query.data?.slackAmplification
  const [amplify, setAmplify] = useState(false)
  const [channelId, setChannelId] = useState('')
  const [customMessage, setCustomMessage] = useState<string | null>(null)
  const channels = useQuery({
    queryKey: ['amplification-channels', workspaceId],
    queryFn: () => integrationsApi.slack.amplificationChannels(workspaceId),
    enabled: !!slack && amplify,
  })
  const options = channels.data ?? []
  const channel = options.find(option => option.id === channelId) ?? (!channelId && options.length === 1 ? options[0] : undefined)
  const message = customMessage ?? slack?.default_message ?? ''
  const needed = (query.data?.companyPagesNeeded ?? []).map((platform) => PLATFORM_NAMES[platform])
  // An account that has stopped working cannot stay chosen.
  const chosen = accounts.filter((a) => !unusable(a) && selected.includes(a.id))
  const started = !!state.text.trim() || filesOf(state).length > 0 || Object.keys(state.versions).length > 0
  const utmProblem = shortLinks && Object.values(state.links?.utm ?? {}).some((own) => own && unknownFields(own.value, shortLinks.utm_fields).length > 0)
    ? 'Fix the UTM values on the Advanced tab.' : null
  const problems = [...new Set([
    selectionProblem(chosen),
    utmProblem,
    ...chosen.flatMap((a) => {
      const { posts, files } = resolvePost(state, a.platform)
      return [...problemsFor(a.platform, posts, files, state.links, signoff), ...(a.platform === 'youtube' ? [...youtubeProblems(state.versions.youtube), ...((a.youtube_visibilities ?? ['private']).includes(state.versions.youtube?.visibility ?? 'private') ? [] : [`${a.name} does not allow the selected visibility.`])] : [])]
    }),
  ].filter((problem): problem is string => problem !== null))]
  const windowNotice = useWindowNotice(workspaceId, mode === 'later' && scheduledAt ? new Date(scheduledAt) : null, [...new Set(chosen.map((a) => a.platform))])
  const ready = chosen.length > 0 && problems.length === 0 && (!slack || !amplify || !!channel) && !windowNotice?.refused

  const publish = useMutation({
    mutationFn: () =>
      socialAccountsApi.createPost(workspaceId, {
        social_account_ids: chosen.map((a) => a.id),
        content: state.text,
        media_asset_id: state.media?.id,
        media_items: toMediaItems(filesOf(state)),
        versions: toSentVersions(state, [...new Set(chosen.map((a) => a.platform))]),
        link_settings: state.links,
        scheduled_for: mode === 'later' ? fromLocalInput(scheduledAt) : undefined,
        engagements: mode === 'later' ? engagements : undefined,
        slack_amplification: slack && amplify && channel
          ? { team_id: channel.team_id, channel_id: channel.id, message }
          : undefined,
        campaign_id: campaignId ?? undefined,
      }),
    onSuccess: ({ warnings }) => {
      const scheduled = mode === 'later'
      const count = `${chosen.length} ${chosen.length === 1 ? 'account' : 'accounts'}`
      toast.success(scheduled ? `Scheduled for ${count}.` : `Publishing to ${count}. Check the calendar for the result.`)
      if (warnings[0]) toast(warnings[0].message)
      queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['drafts'] })
      // The post took the links shown for it; the next one gets its own.
      queryClient.removeQueries({ queryKey: ['short-link', workspaceId] })
      onPublished(scheduled, chosen.map((a) => a.platform))
      setMode(null)
      setSelected([])
      setAmplify(false)
      setChannelId('')
      setCustomMessage(null)
      setScheduledAt('')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The post was not accepted.')),
  })

  const toggle = (id: string, on: boolean) =>
    setSelected((current) => (on ? [...current, id] : current.filter((x) => x !== id)))

  // Accounts grouped by network, each with whether its version fits (spec 5.3).
  const networks = [...new Set(accounts.map((a) => a.platform))] as SocialPlatform[]
  const fitFor = (platform: SocialPlatform) => {
    const { posts, files } = resolvePost(state, platform)
    const limit = query.data?.textLimits?.[platform] ?? PLATFORM_TEXT_LIMITS[platform]
    return { need: mediaNeed(platform, files.length), ...textFit(platform, posts.map((post) => renderMentions(platform, post)), limit) }
  }
  const linkClass = 'text-text-link underline'

  return (
    <section aria-labelledby="publish-to" className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 id="publish-to" className="text-lg font-semibold text-text-primary">Publish to</h2>
        {eligible.length > 0 && (
          <div className="flex items-center gap-1">
            <Button type="button" variant="ghost" size="sm" className="text-text-link" disabled={chosen.length === eligible.length}
              onClick={() => setSelected(eligible.map(account => account.id))}>Select all</Button>
            <Button type="button" variant="ghost" size="sm" className="text-text-link" disabled={!chosen.length}
              onClick={() => setSelected([])}>Select none</Button>
          </div>
        )}
      </div>
      <div className="space-y-4">
        {query.isLoading ? (
          <p className="text-sm text-text-tertiary">Loading accounts…</p>
        ) : query.isError ? (
          <div className="flex items-center gap-3">
            <p className="text-sm text-status-negative-text">Your accounts did not load.</p>
            <Button variant="outline" size="sm" onClick={() => query.refetch()}>Retry</Button>
          </div>
        ) : accounts.length === 0 && needed.length === 0 ? (
          <p className="text-sm text-text-secondary">
            No accounts connected yet.{' '}
            <Link to="/settings?tab=integrations" className={linkClass}>Connect one in Settings.</Link>
          </p>
        ) : (
          <div className="divide-y divide-border-subtle border-t border-border-default">
            {networks.map((platform) => {
              const fit = fitFor(platform)
              const name = PLATFORM_NAMES[platform] ?? platform
              return (
                <fieldset key={platform} className="py-3">
                  <legend className="sr-only">{name}</legend>
                  <div className="flex items-baseline justify-between gap-3 text-sm" aria-hidden>
                    <span className="font-semibold text-text-primary">{name}</span>
                    {fit.need
                      ? <span className="text-status-warning-text">{fit.need}</span>
                      : <span className={fit.over ? 'font-medium text-status-negative-text' : 'text-text-secondary'}>{fit.label}</span>}
                  </div>
                  <p className="sr-only" aria-live="polite">
                    {fit.need ? `${name}: ${fit.need.toLowerCase()}.` : `${name}: ${fit.label} characters${fit.over ? ', too long' : ''}.`}
                  </p>
                  {!fit.need && (
                    <div className="mt-1.5 h-1 rounded-full bg-surface-muted" aria-hidden>
                      <div className={cn('h-full rounded-full', fit.over ? 'bg-status-negative-fill' : 'bg-fill-brand')} style={{ width: `${Math.round(fit.ratio * 100)}%` }} />
                    </div>
                  )}
                  <ul className="mt-2">
                    {accounts.filter((a) => a.platform === platform).map((account) => (
                      <li key={account.id}>
                        <label className={cn('flex min-h-9 items-center gap-3 py-1 text-sm', unusable(account) ? 'opacity-60' : 'cursor-pointer')}>
                          <Checkbox
                            disabled={unusable(account)}
                            checked={!unusable(account) && selected.includes(account.id)}
                            onCheckedChange={(on) => toggle(account.id, on === true)}
                          />
                          <span className="min-w-0 flex-1 truncate text-text-primary">{account.name}</span>
                          <span className="shrink-0 text-text-secondary">
                            {account.needs_reconnect ? 'Reconnect needed' : planLocked(account) ? 'Team plan' : accountKind(account)}
                          </span>
                        </label>
                      </li>
                    ))}
                  </ul>
                </fieldset>
              )
            })}
          </div>
        )}

        {shortLinks?.enabled && onLinksChange && (
          <label className="flex cursor-pointer items-start gap-2 text-sm font-medium">
            <Checkbox
              className="mt-0.5"
              checked={state.links?.shorten ?? shortLinks.shorten_by_default}
              onCheckedChange={(on) => onLinksChange({ ...state.links, skip: state.links?.skip ?? [], shorten: on === true })}
            />
            <span>
              Shorten links
              <span className="block text-xs font-normal text-text-secondary">
                As {shortLinks.host} links that add your UTM values. Instagram captions don’t link.
              </span>
            </span>
          </label>
        )}

        {slack && (
          <div className="space-y-3">
            <label className="flex cursor-pointer items-center gap-2 text-sm font-medium">
              <Checkbox checked={amplify} onCheckedChange={on => setAmplify(on === true)} />
              Amplify via Slack
            </label>
            {amplify && (
              <div className="ml-6 space-y-3">
                <div className="space-y-1">
                  <Label htmlFor="amplification-channel">Slack channel</Label>
                  <select id="amplification-channel" className="block w-full rounded-md border bg-background p-2 text-sm"
                    value={channel?.id ?? ''} onChange={e => setChannelId(e.target.value)}>
                    <option value="">{channels.isLoading ? 'Loading channels…' : 'Choose a channel'}</option>
                    {options.map(option => <option key={option.id} value={option.id}>#{option.name}</option>)}
                  </select>
                  {channels.isError ? <Button type="button" size="sm" variant="outline" onClick={() => channels.refetch()}>Retry loading channels</Button>
                    : channels.isSuccess && !options.length && <p className="text-sm text-text-secondary">
                      No public channel is available. If this Slack team is shared, link a channel with <code>/olli workspace</code> and your workspace name.
                    </p>}
                </div>
                <div className="space-y-1">
                  <Label htmlFor="amplification-message">Slack message</Label>
                  <Textarea id="amplification-message" rows={4} maxLength={1500} value={message}
                    onChange={e => setCustomMessage(e.target.value)} />
                  <p className="text-xs text-text-secondary">
                    {'{User}'} becomes your name. Live links replace [links], or appear at the end if you leave it out.
                    The post also appears in Amplification.
                  </p>
                </div>
              </div>
            )}
          </div>
        )}

        {needed.length > 0 && (
          <p className="text-sm text-text-secondary">
            No {needed.join(' or ')} company page is chosen for this workspace.{' '}
            <Link to="/settings?tab=integrations" className={linkClass}>Choose one in Settings.</Link>
          </p>
        )}

        {accounts.some(planLocked) && (
          <p className="text-sm text-text-secondary">
            Posting to X is part of the Team plan.{' '}
            <Link to={BILLING_PATH} className={linkClass}>Upgrade to post to X.</Link>
          </p>
        )}

        {accounts.some((a) => a.needs_reconnect) && (
          <p className="text-sm text-text-secondary">
            Some accounts need to be reconnected before you can post to them.{' '}
            <Link to="/settings?tab=integrations" className={linkClass}>Reconnect in Settings.</Link>
          </p>
        )}

        {problems.length > 0 && started && (
          <ul className="space-y-1 text-sm text-status-negative-text" role="alert">
            {problems.map((problem) => <li key={problem}>{problem}</li>)}
          </ul>
        )}

        <div className="space-y-2 pt-1">
          <div className="flex flex-wrap items-center gap-2">
            <Button onClick={() => setMode('now')} disabled={!ready}>
              <SendIcon className="mr-1.5 h-4 w-4" aria-hidden /> Post now
            </Button>
            <Button variant="outline" onClick={() => { setEngagements([]); setMode('later') }} disabled={!ready}>
              <CalendarClockIcon className="mr-1.5 h-4 w-4" aria-hidden /> Schedule
            </Button>
          </div>
          {accounts.length > 0 && (
            <p className="text-sm text-text-secondary">
              {chosen.length === 0
                ? 'Choose at least one account.'
                : `${counted(chosen.length, 'account').replace(/^./, (c) => c.toUpperCase())} selected. Each account receives its network's version.`}
            </p>
          )}
          {slot && scheduledAt && (
            <p className="text-sm text-text-secondary">
              Schedule is set to the open slot you picked, {new Date(slot.at).toLocaleString([], { weekday: 'short', hour: 'numeric', minute: '2-digit' })}.
            </p>
          )}
        </div>
      </div>

      <Dialog open={mode !== null} onOpenChange={(open) => !open && setMode(null)}>
        <DialogContent className="max-h-[85dvh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>{mode === 'later' ? 'Schedule post' : 'Post now'}</DialogTitle>
            <DialogDescription>
              Each account receives its network's version.
            </DialogDescription>
          </DialogHeader>
          <ul className="space-y-1 text-sm">
            {chosen.map((a) => (
              <li key={a.id}>{a.name} ({PLATFORM_NAMES[a.platform]}, {shape(state, a)})</li>
            ))}
          </ul>
          {slack && amplify && channel && <p className="text-sm">
            After publication, share live links in <strong>#{channel.name}</strong> and add the post to Amplification.
          </p>}
          {mode === 'later' && (
            <div className="space-y-1.5">
              <NextSlotField
                workspaceId={workspaceId}
                accountIds={chosen.map((a) => a.id)}
                onPick={(at) => setScheduledAt(toLocalInput(at))}
                surface={fromDraft ? 'drafts' : 'compose'}
              />
              <Label htmlFor="publish-at">Date and time</Label>
              <Input
                id="publish-at"
                type="datetime-local"
                value={scheduledAt}
                min={toLocalInput(new Date(Date.now() + 60_000))}
                onChange={(e) => setScheduledAt(e.target.value)}
              />
              <p className="text-xs text-text-secondary">
                In your time zone, {Intl.DateTimeFormat().resolvedOptions().timeZone}.
              </p>
              <WindowNotice notice={windowNotice} />
            </div>
          )}
          {mode === 'later' && chosen.map(target => {
            const firstPost = renderMentions(target.platform, resolvePost(state, target.platform).posts[0] ?? '')
            const mentioned = firstPost.match(/(?<!\w)@[a-z\d_]+/gi)?.map(s => s.toLowerCase()) ?? []
            const actors = accounts.filter(a => a.platform === target.platform && !a.needs_reconnect && a.engagement_actions?.length &&
              (a.id === target.id || target.platform === 'linkedin' || (target.platform === 'twitter' && a.handle && mentioned.includes('@' + a.handle.replace(/^@/, '').toLowerCase()))))
            return (
              <fieldset key={target.id} className="space-y-2 border-t pt-2">
                <legend className="text-sm font-medium">After {target.name} publishes · {PLATFORM_NAMES[target.platform]}</legend>
                {!actors.length && <p className="text-xs text-text-secondary">No connected account has permission for a scheduled engagement here.</p>}
                {actors.map(actor => (
                  <div key={actor.id} className="space-y-2">
                    <p className="text-sm">Act as <strong>{actor.name}</strong></p>
                    {actor.engagement_actions!.map(kind => {
                      const row = engagements.find(a => a.actor_id === actor.id && a.target_id === target.id && a.kind === kind)
                      const patch = (change: Partial<EngagementInput>) => setEngagements(list => list.map(a => a === row ? { ...a, ...change } : a))
                      return (
                        <div key={kind} className="space-y-2">
                          <label className="flex items-center gap-2 text-sm">
                            <Checkbox checked={!!row} onCheckedChange={on => setEngagements(list => on === true
                              ? [...list, { actor_id: actor.id, target_id: target.id, kind, body: '', delay_minutes: 0 }]
                              : list.filter(a => a !== row))} />
                            Auto-{kind}
                          </label>
                          {row && <div className="ml-6 space-y-2">
                            {kind !== 'like' && <label className="block text-sm">
                              {kind === 'comment' ? 'Comment' : 'Repost text (optional)'}
                              <textarea className="block w-full rounded-md border bg-background p-2" value={row.body}
                                maxLength={target.platform === 'twitter' ? 280 : 1250} onChange={e => patch({ body: e.target.value })} />
                            </label>}
                            <label className="block text-sm">Minutes after publication (0–1440)
                              <Input type="number" min={0} max={1440} step={1} value={Number.isFinite(row.delay_minutes) ? row.delay_minutes : ''}
                                onChange={e => patch({ delay_minutes: e.target.valueAsNumber })} />
                            </label>
                          </div>}
                        </div>
                      )
                    })}
                  </div>
                ))}
              </fieldset>
            )
          })}
          <DialogFooter>
            <Button variant="outline" onClick={() => setMode(null)}>Cancel</Button>
            <Button onClick={() => publish.mutate()} disabled={!ready || publish.isPending || (mode === 'later' && (!scheduledAt || engagements.length > 64 || engagements.some(a => (a.kind === 'comment' && !a.body.trim()) || !Number.isInteger(a.delay_minutes) || a.delay_minutes < 0 || a.delay_minutes > 1440)))}>
              {publish.isPending ? 'Sending...' : mode === 'later' ? 'Schedule' : 'Publish'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </section>
  )
}
