import { useEffect, useId, useState, type ReactNode } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient, type UseQueryResult } from '@tanstack/react-query'
import { CalendarClockIcon, SendIcon } from '@olli-social/icons/react'
import { AlertCircle } from 'lucide-react'
import toast from 'react-hot-toast'
import { integrationsApi } from '@/api/integrations'
import { Textarea } from '@/components/ui/textarea'
import { socialAccountsApi, type EngagementInput, type SocialAccountsResponse } from '@/api/socialAccounts'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Switch } from '@/components/ui/switch'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { filesOf, youtubeProblems, problemsFor, resolvePost, toMediaItems, toSentVersions, type ComposerState } from '@/lib/composer'
import { renderMentions } from '@/lib/mentions'
import { knownShortLinkSettings, unknownFields, type LinkChoice } from '@/lib/shortLinks'
import { PLATFORM_NAMES, fromLocalInput, selectionProblem, toLocalInput } from '@/lib/social'
import type { SocialAccount, SocialPlatform } from '@/types'
import { counted } from '@/utils/tabSentences'
import { apiErrorMessage } from '@/utils/apiError'
import { NextSlotField, WindowNotice } from '@/components/posting/NextSlotField'
import { unusableAccount } from '@/components/compose/AccountPicker'
import { useWindowNotice } from '@/hooks/usePostingWindows'
import { suggestionLine, type ScheduleSuggestion } from '@/utils/scheduleSuggestion'

interface Props {
  workspaceId: string
  state: ComposerState
  accountsQuery: UseQueryResult<SocialAccountsResponse>
  campaignId: string | null
  /** The accounts chosen in Publish to (AccountPicker). */
  selected: string[]
  onSelectedChange: (ids: string[]) => void
  /** The plan leaves X out: X accounts cannot be chosen. */
  xLocked?: boolean
  /** The plan adds a closing line to every post. */
  signoff?: boolean
  onPublished: (scheduled: boolean, platforms: string[]) => void
  onLinksChange?: (links: LinkChoice) => void
  /** An open slot picked on the Calendar (spec 8.2): its time is the schedule's. */
  slot?: { at: string; networks: string[] } | null
  /** The time the scheduling agent suggested for the draft being scheduled. */
  suggestion?: ScheduleSuggestion | null
  /** The drafts in the editor, so the agent drafts among them are approved when the post goes out. */
  draftIds?: string[]
  /** What else can be done with the post, beside Schedule and Post now: saving it as a draft. */
  actions?: ReactNode
  /** Opens a network's tab, to fix what stops it. */
  onOpenNetwork?: (platform: SocialPlatform) => void
}

/** How one account's post will go out: a single post or a thread. */
function shape(state: ComposerState, account: SocialAccount): string {
  const count = resolvePost(state, account.platform).posts.length
  return count > 1 ? `thread of ${count}` : '1 post'
}

/** How the post goes out to the accounts chosen in Publish to: now or on a schedule. */
export function PublishPanel({ workspaceId, state, accountsQuery: query, selected, onSelectedChange: setSelected, campaignId, xLocked = false, signoff = false, onPublished, onLinksChange, slot = null, suggestion = null, draftIds = [], actions, onOpenNetwork }: Props) {
  const queryClient = useQueryClient()
  // Drafts are scheduled here, opened with ?draft= (spec 5.4).
  const fromDraft = useSearchParams()[0].has('draft')
  const [mode, setMode] = useState<'now' | 'later' | null>(null)
  const [scheduledAt, setScheduledAt] = useState(slot ? toLocalInput(slot.at) : '')
  // A draft's suggested time fills an empty schedule once the draft has loaded.
  const suggestedAt = suggestion?.at ? toLocalInput(suggestion.at) : ''
  useEffect(() => {
    if (suggestedAt && !slot) setScheduledAt((current) => current || suggestedAt)
  }, [suggestedAt, slot])

  const [engagements, setEngagements] = useState<EngagementInput[]>([])
  const shortLinks = knownShortLinkSettings()
  const accounts = query.data?.accounts ?? []
  const unusable = (account: SocialAccount) => unusableAccount(account, xLocked)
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
  // An account that has stopped working cannot stay chosen.
  const chosen = accounts.filter((a) => !unusable(a) && selected.includes(a.id))
  const started = !!state.text.trim() || filesOf(state).length > 0 || Object.keys(state.versions).length > 0
  const utmProblem = shortLinks && Object.values(state.links?.utm ?? {}).some((own) => own && unknownFields(own.value, shortLinks.utm_fields).length > 0)
    ? 'Fix the UTM values on the Advanced tab.' : null
  // What stops the post going out: by network, then what concerns the whole post.
  const problems = [
    ...[...new Set(chosen.map((a) => a.platform))].map((platform) => {
      const { posts, files } = resolvePost(state, platform)
      return { platform, details: [...new Set([
        ...problemsFor(platform, posts, files, state.links, signoff),
        ...(platform === 'youtube' ? youtubeProblems(state.versions.youtube) : []),
        ...chosen.filter((a) => a.platform === platform && platform === 'youtube' && !(a.youtube_visibilities ?? ['private']).includes(state.versions.youtube?.visibility ?? 'private'))
          .map((a) => `${a.name} does not allow the selected visibility.`),
      ])] }
    }),
    { platform: null, details: [chosen.length > 0 ? selectionProblem(chosen) : null, utmProblem].filter((detail): detail is string => !!detail) },
  ].filter((group) => group.details.length > 0)
  const windowNotice = useWindowNotice(workspaceId, mode === 'later' && scheduledAt ? new Date(scheduledAt) : null, [...new Set(chosen.map((a) => a.platform))])
  const ready = chosen.length > 0 && problems.length === 0 && (!slack || !amplify || !!channel) && !windowNotice?.refused

  const selectedCount = counted(chosen.length, 'account').replace(/^./, (c) => c.toUpperCase())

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
        draft_ids: draftIds.length ? draftIds : undefined,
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

  return (
    <section aria-label="Publish" className="space-y-4">
      {((shortLinks?.enabled && onLinksChange) || slack) && (
        <div className="divide-y divide-border-subtle border-y border-border-subtle">
          {shortLinks?.enabled && onLinksChange && (
            <OptionRow
              label="Shorten links"
              help={`As ${shortLinks.host} links that add your UTM values. Instagram captions don’t link.`}
              checked={state.links?.shorten ?? shortLinks.shorten_by_default}
              onChange={(shorten) => onLinksChange({ ...state.links, skip: state.links?.skip ?? [], shorten })}
            />
          )}
          {slack && (
            <OptionRow label="Amplify via Slack" help="Shares the live links in a channel once the post is out." checked={amplify} onChange={setAmplify}>
              {amplify && (
                <div className="space-y-3 pb-4">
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
            </OptionRow>
          )}
        </div>
      )}

      {problems.length > 0 && started && (
        <div role="alert" className="space-y-1.5">
          <h3 className="text-sm font-medium text-text-primary">Fix before posting</h3>
          <ul className="space-y-1.5 text-sm">
            {problems.map(({ platform, details }) => (
              <li key={platform ?? 'post'} className="flex items-start gap-2">
                <AlertCircle className="mt-0.5 h-4 w-4 shrink-0 text-destructive" aria-hidden />
                <span className="min-w-0 text-status-negative-text">
                  {platform && (onOpenNetwork
                    ? <button type="button" className="mr-1.5 font-medium text-text-primary underline underline-offset-2" onClick={() => onOpenNetwork(platform)}>{PLATFORM_NAMES[platform]}</button>
                    : <span className="mr-1.5 font-medium text-text-primary">{PLATFORM_NAMES[platform]}</span>)}
                  {details.join(' ')}
                </span>
              </li>
            ))}
          </ul>
        </div>
      )}

      <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
        <div className="min-w-0 space-y-1 text-sm text-text-secondary">
          {accounts.length > 0 && (
            <p>
              {chosen.length === 0
                ? 'Choose at least one account in Publish to.'
                : !started
                  ? `${selectedCount} selected. Write something or add media to post.`
                  : `${selectedCount} selected. Each gets its network’s version.`}
            </p>
          )}
          {slot && scheduledAt && (
            <p>
              Schedule is set to the open slot you picked, {new Date(slot.at).toLocaleString([], { weekday: 'short', hour: 'numeric', minute: '2-digit' })}.
            </p>
          )}
        </div>
        <div className="flex shrink-0 flex-wrap items-center gap-2 max-sm:[&>button]:flex-1">
          {actions}
          <Button variant="outline" onClick={() => { setEngagements([]); setMode('later') }} disabled={!ready}>
            <CalendarClockIcon className="h-4 w-4" aria-hidden /> Schedule
          </Button>
          <Button onClick={() => setMode('now')} disabled={!ready} className="max-sm:basis-full">
            <SendIcon className="h-4 w-4" aria-hidden /> Post now
          </Button>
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
              {suggestion && scheduledAt === suggestedAt && (
                <p className="text-sm text-text-secondary">
                  <span className="text-text-primary">{suggestionLine(suggestion)}</span> {suggestion.reason}
                </p>
              )}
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

/** One choice about how the post goes out, with what it opens under it. */
function OptionRow({ label, help, checked, onChange, children }: { label: string; help: string; checked: boolean; onChange: (on: boolean) => void; children?: ReactNode }) {
  const id = useId()
  return (
    <div>
      <div className="flex items-center justify-between gap-4 py-3">
        <label htmlFor={id} className="min-w-0 flex-1 cursor-pointer text-sm font-medium text-text-primary">
          {label}
          <span id={`${id}-help`} className="block text-xs font-normal text-text-secondary">{help}</span>
        </label>
        <Switch id={id} checked={checked} onCheckedChange={onChange} aria-label={label} aria-describedby={`${id}-help`} />
      </div>
      {children}
    </div>
  )
}
