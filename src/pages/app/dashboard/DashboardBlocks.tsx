import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link, useNavigate } from 'react-router-dom'
import { ArrowDownIcon, ArrowUpIcon } from '@olli-social/icons/react'
import type { Dashboard, ReadyItem } from '@/api/goals'
import { assetsApi } from '@/api/assets'
import { feedApi } from '@/api/feed'
import { CompactGoal, FirstAction, StreakStrip } from '@/components/goals/GoalPieces'
import { Button } from '@/components/ui/button'
import { trackEvent } from '@/lib/posthog'
import { daysAgo, networkName } from '@/utils/goals'
import { periodChange, type PeriodChange } from '@/utils/periodChange'
import { timeLabel, type DayGroup } from '@/utils/scheduledPosts'
import { groupPosts } from '@/utils/tabSentences'
import type { CalendarEvent, Campaign } from '@/types'
import type { PostAnalyticsEntry } from '@/types/analytics'

// The Dashboard's additions behind the goals module (spec 10): Needs attention
// and Ready to share in the main column, Your week at the top of the side column.

const heading = 'text-lg font-semibold text-text-primary'
const rule = 'divide-y divide-border-default border-y border-border-default'
const shortDate = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })

export function NeedsAttention({ attention }: { attention: Dashboard['needs_attention'] }) {
  const now = new Date()
  // Drafts have their own page and are not listed here.
  const { failed_posts: failed, open_requests: requests } = attention
  const empty = failed.length === 0 && requests.length === 0

  return (
    <section aria-labelledby="needs-attention" className="space-y-3">
      <h2 id="needs-attention" className={heading}>Needs attention</h2>
      {empty ? (
        <p className="border-t border-border-default py-4 text-sm text-text-secondary">Nothing needs your attention.</p>
      ) : (
        <ul className={rule}>
          {failed.map((post) => (
            <Row key={post.id} action={<Button asChild variant="outline" size="sm"><Link to={`/calendar/${post.id}`}>Review</Link></Button>}>
              <p className="font-semibold text-status-negative-text">{networkName(post.platform)} post failed to publish</p>
              <p className="line-clamp-2 text-text-primary">{post.content}</p>
              <p className="text-sm text-text-secondary">{[post.error, daysAgo(post.failed_at, now)].filter(Boolean).join(' · ')}</p>
            </Row>
          ))}
          {requests.map((request) => (
            <Row key={request.id} action={<Button asChild variant="outline" size="sm"><Link to={`/amplification/${request.id}`}>Open request</Link></Button>}>
              <p className="font-semibold text-text-primary">An amplification request is waiting for you</p>
              <p className="text-sm text-text-secondary">
                {request.submitted_by ? `Submitted by ${request.submitted_by} ` : 'Submitted '}{daysAgo(request.created_at, now)}
              </p>
            </Row>
          ))}
        </ul>
      )}
    </section>
  )
}

function Row({ children, action }: { children: React.ReactNode; action: React.ReactNode }) {
  return (
    <li className="flex flex-wrap items-center justify-between gap-x-6 gap-y-2 py-4">
      <div className="min-w-0 flex-1 basis-64 space-y-0.5">{children}</div>
      {action}
    </li>
  )
}

const isPost = (item: ReadyItem) => item.source_type === 'company_post' || item.source_type === 'member_post'

export function ReadyToShare({ workspaceId, items }: { workspaceId: string; items: ReadyItem[] }) {
  const navigate = useNavigate()
  const use = (item: ReadyItem) => {
    const action = isPost(item) ? 'reshare' : 'write_post'
    trackEvent('feed_item_used', { action, source_type: item.source_type, surface: 'dashboard' })
    const text = isPost(item) ? item.url : [item.title, item.url].filter(Boolean).join('\n\n')
    navigate(`/compose?${new URLSearchParams({ text })}`)
  }

  return (
    <section aria-labelledby="ready-to-share" className="space-y-3">
      <div className="flex items-center justify-between">
        <h2 id="ready-to-share" className={heading}>Ready to share</h2>
        <Link to="/feed" className="text-text-link underline underline-offset-4">Open feed</Link>
      </div>
      {items.length === 0 ? (
        <p className="border-t border-border-default py-4 text-sm text-text-secondary">Nothing is approved to share yet.</p>
      ) : (
        <ul className={rule}>
          {items.map((item) => (
            <li key={item.id} className="flex flex-wrap items-center gap-x-5 gap-y-3 py-4">
              <div className="min-w-0 flex-1 basis-56 space-y-0.5">
                <p className={isPost(item) ? 'line-clamp-2 text-text-primary' : 'font-semibold text-text-primary'}>
                  {isPost(item) ? item.body_text || item.title : item.title || item.url}
                </p>
                <p className="text-sm text-text-secondary">
                  {[item.site_name, item.approved_at && shortDate(item.approved_at), item.pinned && 'Pinned'].filter(Boolean).join(' · ')}
                </p>
              </div>
              <Thumb workspaceId={workspaceId} item={item} />
              <Button variant="outline" size="sm" onClick={() => use(item)}>{isPost(item) ? 'Reshare' : 'Write a post'}</Button>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

// The item's picture from Olli's own copy; the API needs the session, so it is fetched.
function Thumb({ workspaceId, item }: { workspaceId: string; item: ReadyItem }) {
  const [src, setSrc] = useState<string | null>(null)
  useEffect(() => {
    if (!item.image_path) return
    let url: string | null = null
    let stale = false
    feedApi.image(workspaceId, item.id, 'card')
      .then((blob) => { if (!stale) { url = URL.createObjectURL(blob); setSrc(url) } })
      .catch(() => undefined)
    return () => { stale = true; if (url) URL.revokeObjectURL(url) }
  }, [workspaceId, item.id, item.image_path])
  if (!item.image_path) return null
  return src
    ? <img src={src} alt="" width={96} height={50} className="h-[50px] w-[96px] shrink-0 rounded-md border border-border-default object-cover" />
    : <div aria-hidden className="h-[50px] w-[96px] shrink-0 rounded-md bg-surface-muted" />
}

export function YourWeek({ dashboard }: { dashboard: Dashboard }) {
  const { next_action: action, streak, goals } = dashboard
  return (
    <section aria-labelledby="your-week" className="space-y-3">
      <div className="flex items-center justify-between border-b border-border-default pb-3">
        <h2 id="your-week" className={heading}>Your week</h2>
        <Link to="/goals" className="text-text-link underline underline-offset-4">All goals</Link>
      </div>
      {action && <div className="border-b border-border-default pb-4"><FirstAction action={action} /></div>}
      <div className="space-y-3 border-b border-border-default pb-4">
        <p className="text-sm text-text-primary">
          <span className="font-semibold">{streak.current_weeks} {streak.current_weeks === 1 ? 'week' : 'weeks'}</span> in a row with a post
        </p>
        <StreakStrip streak={streak} labels={false} />
      </div>
      {goals.length === 0 ? (
        <p className="text-sm text-text-secondary"><Link to="/goals" className="text-text-link underline underline-offset-4">Add a goal</Link> to track your week.</p>
      ) : (
        <ul className="divide-y divide-border-default">{goals.map((goal) => <CompactGoal key={goal.id} goal={goal} />)}</ul>
      )}
    </section>
  )
}

// Phase 6 (spec 5.1): the old count tiles, recent campaigns and recent posts.

export interface Metric {
  label: string
  /** null when the figure is not available: shown as a dash, never a guess. */
  value: number | null | undefined
  /** The page with the detail, when there is one. */
  to?: string
  detail: string
  /**
   * The same figure for the 30 days before. Left out when there is no honest
   * previous value (a count of now, such as active campaigns): no comparison is shown.
   */
  previous?: number | null
  /** A rise is good news (posts, reach). Otherwise a rise is shown in neutral grey, like any fall. */
  riseIsGood?: boolean
}

/** The last 30 days as a row of tiles under the page header: label, big number, link to the detail. */
export function MetricsGallery({ metrics }: { metrics: Metric[] }) {
  return (
    <section aria-labelledby="last-30-days" className="mb-12 space-y-3">
      <h2 id="last-30-days" className="sr-only">Last 30 days</h2>
      <dl className="grid grid-cols-2 gap-3 sm:grid-cols-3 xl:grid-cols-6">
        {metrics.map((metric) => {
          const known = metric.value != null
          const change = periodChange(metric.value, metric.previous, 'the previous 30 days')
          const body = (
            <>
              <dt className="text-sm text-text-secondary">{metric.label}</dt>
              <dd className="mt-1 text-3xl font-semibold leading-tight tabular-nums text-text-primary">
                {known ? metric.value!.toLocaleString('en-US') : <span aria-label="No reading" className="text-text-tertiary">{'\u2014'}</span>}
              </dd>
              <p className="mt-1 text-xs text-text-secondary">{metric.detail}</p>
              {change && <ChangeLine change={change} riseIsGood={metric.riseIsGood ?? false} />}
            </>
          )
          const box = 'flex h-full flex-col rounded-lg border border-border-subtle bg-surface-raised p-4'
          return (
            <div key={metric.label}>
              {metric.to ? (
                <Link to={metric.to} className={`${box} transition-colors hover:border-border-default hover:bg-surface-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring`}>
                  {body}
                </Link>
              ) : (
                <div className={box}>{body}</div>
              )}
            </div>
          )
        })}
      </dl>
    </section>
  )
}

// The change against the previous 30 days, pinned to the foot of the tile so the
// lines sit level across a row. The arrow carries the direction; colour only
// marks good news, so a fall is grey rather than red.
function ChangeLine({ change, riseIsGood }: { change: PeriodChange; riseIsGood: boolean }) {
  const Arrow = change.direction === 'up' ? ArrowUpIcon : change.direction === 'down' ? ArrowDownIcon : null
  const tone = change.direction === 'up' && riseIsGood ? 'text-status-positive-text' : 'text-text-secondary'
  return (
    <dd className={`mt-auto flex items-center gap-1 pt-3 text-xs font-medium tabular-nums ${tone}`} title={change.sentence}>
      {Arrow && <Arrow className="h-3 w-3 shrink-0" aria-hidden />}
      <span aria-hidden>
        {change.direction === 'flat' ? 'No change' : change.amount}
        {change.direction !== 'flat' && change.percent && <span className="font-normal"> · {change.percent}</span>}
      </span>
      <span className="sr-only">{change.sentence}</span>
    </dd>
  )
}

const DRAFT_STATUS = { label: 'Draft', dot: 'bg-text-tertiary', text: 'text-text-secondary' }
const CAMPAIGN_STATUS: Record<string, { label: string; dot: string; text: string }> = {
  active: { label: 'Active', dot: 'bg-status-positive-fill', text: 'text-status-positive-text' },
  completed: { label: 'Completed', dot: 'bg-text-tertiary', text: 'text-text-secondary' },
  archived: { label: 'Archived', dot: 'bg-border-default', text: 'text-text-tertiary' },
}

export function RecentCampaigns({ campaigns, loading }: { campaigns: Campaign[]; loading: boolean }) {
  return (
    <section aria-labelledby="recent-campaigns" className="space-y-3">
      <div className="flex items-baseline justify-between gap-4">
        <h2 id="recent-campaigns" className={heading}>Recent campaigns</h2>
        <Link to="/campaigns" className="text-sm text-text-link underline">View all<span className="sr-only"> campaigns</span></Link>
      </div>
      {loading ? (
        <p className="border-t border-border-default py-4 text-sm text-text-tertiary">Loading campaigns…</p>
      ) : campaigns.length === 0 ? (
        <p className="border-t border-border-default py-4 text-sm text-text-secondary">No campaigns yet.</p>
      ) : (
        <ul className={rule}>
          {campaigns.map((campaign) => {
            const status = CAMPAIGN_STATUS[campaign.status] ?? DRAFT_STATUS
            return (
              <li key={campaign.id} className="flex items-start justify-between gap-4 py-3">
                <div className="min-w-0">
                  <Link to={`/campaigns/${campaign.id}`} className="font-semibold text-text-primary hover:underline">{campaign.title}</Link>
                  <p className="text-sm text-text-secondary">
                    {campaign.assigned_user_count === 1 ? '1 member assigned' : `${campaign.assigned_user_count.toLocaleString('en-US')} members assigned`}
                  </p>
                </div>
                <span className={`flex shrink-0 items-center gap-1.5 text-sm ${status.text}`}>
                  <span className={`h-2 w-2 rounded-full ${status.dot}`} aria-hidden />
                  {status.label}
                </span>
              </li>
            )
          })}
        </ul>
      )}
    </section>
  )
}

/** Recent posts with their impressions, drawn as in Drafts and Analytics: one line per post, its networks in the meta line. */
export function PublishedRecently({ posts }: { posts: PostAnalyticsEntry[] }) {
  const isRead = (post: PostAnalyticsEntry) => post.platform === 'linkedin' || !!post.synced_at
  const groups = groupPosts(posts, isRead)
    .sort((a, b) => (b.published_at ?? '').localeCompare(a.published_at ?? ''))
    .slice(0, 3)

  return (
    <section aria-labelledby="published-recently" className="space-y-3">
      <div className="flex items-baseline justify-between gap-4">
        <h2 id="published-recently" className={heading}>Published recently</h2>
        <Link to="/analytics" className="text-sm text-text-link underline">All readings</Link>
      </div>
      {groups.length === 0 ? (
        <p className="border-t border-border-default py-4 text-sm text-text-secondary">Nothing published in the last 30 days.</p>
      ) : (
        <ul className={rule}>
          {groups.map((group) => (
            <li key={group.key} className="flex items-center justify-between gap-6 py-4">
              <div className="min-w-0">
                <p className="line-clamp-2 text-text-primary">{group.text || 'A post with no text'}</p>
                <p className="text-sm text-text-secondary">
                  {[group.published_at && shortDate(group.published_at), group.posts.map((p) => networkName(p.platform)).join(', ')].filter(Boolean).join(' · ')}
                </p>
              </div>
              <p className="shrink-0 text-sm text-text-secondary">
                {group.totals
                  ? <><span className="font-semibold tabular-nums text-text-primary">{group.totals.impressions.toLocaleString('en-US')}</span> {group.totals.impressions === 1 ? 'impression' : 'impressions'}</>
                  : 'No reading yet'}
              </p>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}

const eventNetwork = (event: CalendarEvent) => {
  const platform = event.social_account?.platform ?? event.platform
  return platform ? networkName(platform) : null
}

/** One line: the post's first line of text, else its title. */
const firstLine = (event: CalendarEvent) => (event.content ?? '').split('\n').find((line) => line.trim())?.trim() || event.title || 'A post with no text'

function ScheduledThumb({ workspaceId, event }: { workspaceId: string; event: CalendarEvent }) {
  const assetId = event.media_items?.[0]?.asset_id ?? event.media_asset_id
  const { data } = useQuery({
    queryKey: ['assets', workspaceId, assetId],
    queryFn: () => assetsApi.get(workspaceId, assetId!),
    enabled: !!assetId,
    staleTime: 5 * 60_000,
  })
  if (!assetId) return null
  const src = data ? (data.thumbnail_url ?? (data.asset_type === 'image' ? data.file_url ?? data.url : null)) : null
  return src
    ? <img src={src} alt="" width={56} height={40} loading="lazy" className="h-10 w-14 shrink-0 rounded-md border border-border-default object-cover" />
    : <div aria-hidden className="h-10 w-14 shrink-0 rounded-md bg-surface-muted" />
}

/** The next scheduled posts, earliest first, under day headings in the workspace's time zone. */
export function ScheduledFeed({ workspaceId, groups, timeZone, loading, failed }: {
  workspaceId: string
  groups: DayGroup<CalendarEvent>[]
  timeZone: string
  loading: boolean
  failed: boolean
}) {
  return (
    <section aria-labelledby="scheduled" className="space-y-3">
      <div className="flex items-baseline justify-between gap-4">
        <h2 id="scheduled" className={heading}>Scheduled</h2>
        <Link to="/calendar" className="text-sm text-text-link underline">See all in Calendar</Link>
      </div>
      {loading ? (
        <p className="border-t border-border-default py-4 text-sm text-text-tertiary">Loading scheduled posts…</p>
      ) : failed ? (
        <p className="border-t border-border-default py-4 text-sm text-text-secondary">Scheduled posts could not be loaded.</p>
      ) : groups.length === 0 ? (
        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-border-default py-4">
          <p className="text-sm text-text-secondary">Nothing is scheduled.</p>
          <Button asChild variant="outline" size="sm"><Link to="/compose">Schedule a post</Link></Button>
        </div>
      ) : (
        <div className="space-y-6">
          {groups.map((group) => (
            <div key={group.ymd}>
              <h3 className="mb-1 text-sm font-semibold text-text-secondary">{group.heading}</h3>
              <ul className={rule}>
                {group.events.map((event) => (
                  <li key={event.id}>
                    <Link
                      to={`/calendar/${event.id}`}
                      className="flex items-center gap-4 py-3 hover:bg-surface-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
                    >
                      <time dateTime={event.scheduled_for} className="w-[4.5rem] shrink-0 text-sm font-semibold tabular-nums text-text-primary">
                        {timeLabel(event.scheduled_for, timeZone)}
                      </time>
                      <div className="min-w-0 flex-1">
                        <p className="line-clamp-2 break-words text-text-primary">{firstLine(event)}</p>
                        <p className="truncate text-sm text-text-secondary">
                          {[eventNetwork(event), event.social_account?.name].filter(Boolean).join(' · ')}
                        </p>
                      </div>
                      <ScheduledThumb workspaceId={workspaceId} event={event} />
                    </Link>
                  </li>
                ))}
              </ul>
            </div>
          ))}
        </div>
      )}
    </section>
  )
}
