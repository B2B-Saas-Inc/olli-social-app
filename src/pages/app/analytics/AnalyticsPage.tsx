import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import {
  XAxis, YAxis, CartesianGrid, Tooltip as RechartsTooltip, ResponsiveContainer, AreaChart, Area,
} from 'recharts'
import { useWorkspace } from '@/hooks/useWorkspace'
import { analyticsApi } from '@/api/analytics'
import { usePostAnalytics, useEmployeeReach, useExtensionSnapshots, useExtensionToken } from '@/hooks/useAnalytics'
import type { PostAnalyticsEntry, PostAnalyticsSummary } from '@/types/analytics'
import { NetworkBreakdown, networkName, networkRows, reachReadings } from './NetworkBreakdown'
import { EmployeeReach } from './EmployeeReach'
import { PageHeader } from '@/components/shared/PageHeader'
import { SideColumnLayout, SideColumnToggle } from '@/components/layout/SideColumn'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { formatNumber, formatCurrency, formatDate } from '@/lib/utils'
import { analyticsSentence, assetPhrase, groupPosts, periodPhrase } from '@/utils/tabSentences'

const PERIOD_OPTIONS = [
  { value: 'last_7_days', label: 'Last 7 days' },
  { value: 'last_30_days', label: 'Last 30 days' },
  { value: 'current_month', label: 'This month' },
  { value: 'last_month', label: 'Last month' },
  { value: 'last_90_days', label: 'Last 90 days' },
]

const NO_READING = <span className="text-text-secondary">No reading</span>

/** A labelled figure; "No reading" when nothing has been read (spec 4.4). */
function Figure({ label, value, suffix = '' }: { label: string; value: string | number | null | undefined; suffix?: string }) {
  return (
    <div>
      <dt className="text-sm text-text-secondary">{label}</dt>
      <dd className="text-2xl font-semibold tabular-nums text-text-primary">
        {value == null ? <span className="text-base font-normal text-text-secondary">No reading</span> : `${typeof value === 'number' ? formatNumber(value) : value}${suffix}`}
      </dd>
    </div>
  )
}

/** One leading figure, then each other metric once (spec 5.5). */
function KeyFigures({ totals, period }: { totals: PostAnalyticsSummary; period: string }) {
  const delta = totals.follower_delta
  return (
    <div className="flex flex-wrap items-end gap-x-14 gap-y-6 border-b border-border-default pb-8">
      <p className="flex items-center gap-4">
        <span className="text-7xl font-bold leading-none tracking-tight tabular-nums text-text-primary">{formatNumber(totals.total_impressions)}</span>
        <span className="max-w-[220px] text-lg text-text-secondary">impressions and views {periodPhrase(period)}</span>
      </p>
      <dl className="flex flex-wrap gap-x-10 gap-y-4">
        <Figure label="Total engagement" value={totals.total_engagement} />
        <Figure label="Engagement rate" value={`${totals.engagement_rate.toFixed(2)}%`} />
        <Figure label="Shares" value={totals.total_shares} />
        <div>
          <dt className="text-sm text-text-secondary">Followers</dt>
          <dd className="text-2xl font-semibold tabular-nums text-text-primary">
            {totals.follower_count == null ? <span className="text-base font-normal text-text-secondary">No reading</span> : formatNumber(totals.follower_count)}
            {delta != null && delta !== 0 && (
              <span className="ml-2 text-sm font-normal text-text-secondary">{delta > 0 ? 'up' : 'down'} {formatNumber(Math.abs(delta))} on 30 days ago</span>
            )}
          </dd>
        </div>
        <Figure label="Earned media value" value={`$${formatNumber(Math.round(totals.emv_usd ?? 0))}`} />
      </dl>
    </div>
  )
}

/** The figures only Reddit has, in one line: "98% upvoted · 1 repost · 1 award · Most views from Finland (76.6%)". */
function redditInsights(post: PostAnalyticsEntry): string {
  const { upvote_ratio: ratio, reposts, awards, top_countries: countries } = post.insights ?? {}
  const top = countries?.[0]
  return [
    ratio != null && `${ratio}% upvoted`,
    reposts ? `${formatNumber(reposts)} ${reposts === 1 ? 'repost' : 'reposts'}` : null,
    awards ? `${formatNumber(awards)} ${awards === 1 ? 'award' : 'awards'}` : null,
    top && `Most views from ${top.name} (${top.percent}%)`,
  ].filter(Boolean).join(' · ')
}

/** Posts grouped, with a line per network under each (spec 5.5). */
function ByPost({ posts, unavailable }: { posts: PostAnalyticsEntry[]; unavailable: Map<string, Set<string>> }) {
  const isRead = (post: PostAnalyticsEntry) => post.platform === 'linkedin' || !!post.synced_at
  const groups = groupPosts(posts, isRead)
  const cell = (post: PostAnalyticsEntry, metric: 'impressions' | 'likes' | 'comments' | 'shares') => {
    // Reddit shows views and shares only to a post's author, so a post added by someone else has neither.
    if (post.platform === 'reddit' && post.views == null && (metric === 'impressions' || metric === 'shares')) return NO_READING
    const missing = new Set([...(unavailable.get(post.platform) ?? []), ...(post.unread ?? [])])
    const notReported = metric === 'impressions' ? missing.has('impressions') && missing.has('views') : missing.has(metric)
    return notReported ? NO_READING : formatNumber(post[metric])
  }
  const NUM = 'py-1.5 pl-4 text-right tabular-nums'

  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[600px] text-sm">
        <caption className="sr-only">Readings by post, with a line for each network</caption>
        <thead>
          <tr className="border-b border-border-default text-left text-text-secondary">
            <th scope="col" className="py-2 pr-4 font-medium">Post and network</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Impressions and views</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Likes</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Comments</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Shares</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Engagement rate</th>
          </tr>
        </thead>
        {groups.map((group) => (
          <tbody key={group.key} className="border-b border-border-subtle">
            <tr>
              <th scope="rowgroup" className="pb-2 pr-4 pt-4 text-left font-normal">
                <span className="line-clamp-2 max-w-[560px] text-base text-text-primary">{group.text || 'A post with no text'}</span>
                {group.published_at && <span className="block text-text-secondary">{formatDate(group.published_at)}</span>}
              </th>
              {group.totals ? (
                <>
                  <td className="pt-4 pl-4 text-right align-top font-semibold tabular-nums">{formatNumber(group.totals.impressions)}</td>
                  <td className="pt-4 pl-4 text-right align-top font-semibold tabular-nums">{formatNumber(group.totals.likes)}</td>
                  <td className="pt-4 pl-4 text-right align-top font-semibold tabular-nums">{formatNumber(group.totals.comments)}</td>
                  <td className="pt-4 pl-4 text-right align-top font-semibold tabular-nums">{formatNumber(group.totals.shares)}</td>
                  <td className="pt-4 pl-4 text-right align-top font-semibold tabular-nums">{group.totals.rate.toFixed(2)}%</td>
                </>
              ) : (
                <td colSpan={5} className="pt-4 pl-4 text-right align-top text-text-secondary">No reading yet</td>
              )}
            </tr>
            {group.posts.map((post) => (
              <tr key={post.id}>
                <th scope="row" className="py-1.5 pl-4 pr-4 text-left font-normal text-text-primary">
                  {post.url ? (
                    <a href={post.url} target="_blank" rel="noreferrer" className="hover:underline">
                      {networkName(post.platform)}<span className="sr-only"> (opens the post in a new tab)</span>
                    </a>
                  ) : networkName(post.platform)}
                  {redditInsights(post) && <span className="block text-xs text-text-secondary">{redditInsights(post)}</span>}
                </th>
                {isRead(post) ? (
                  <>
                    <td className={NUM}>{cell(post, 'impressions')}</td>
                    <td className={NUM}>{cell(post, 'likes')}</td>
                    <td className={NUM}>{cell(post, 'comments')}</td>
                    <td className={NUM}>{cell(post, 'shares')}</td>
                    <td className={NUM}>{post.impressions > 0 ? `${post.engagement_rate.toFixed(2)}%` : NO_READING}</td>
                  </>
                ) : (
                  <td colSpan={5} className="py-1.5 pl-4 text-right text-text-secondary">No reading yet</td>
                )}
              </tr>
            ))}
            <tr aria-hidden><td colSpan={6} className="h-3" /></tr>
          </tbody>
        ))}
      </table>
    </div>
  )
}

function ExtensionMetricsSection() {
  const { token } = useExtensionToken()
  const { data: profileViews } = useExtensionSnapshots('profile_views')
  const { data: searchAppearances } = useExtensionSnapshots('search_appearances')
  const { data: ssiSnapshots } = useExtensionSnapshots('ssi_score')

  const hasReadings = !!(profileViews?.length || searchAppearances?.length || ssiSnapshots?.length)
  const latestProfileViews = profileViews?.[0]?.data?.count as number | undefined
  const latestSearchAppearances = searchAppearances?.[0]?.data?.count as number | undefined
  const latestSSI = ssiSnapshots?.[0]?.data?.score as number | undefined

  return (
    <section aria-labelledby="your-profile" className="space-y-3">
      <h2 id="your-profile" className="text-xl font-semibold text-text-primary">Your LinkedIn profile</h2>
      {!token && !hasReadings ? (
        <p className="max-w-[640px] text-text-secondary">
          The Olli Chrome extension reads your profile views, search appearances and Social Selling Index.{' '}
          <Link to="/settings?tab=integrations" className="text-text-link underline">Set up the extension</Link>
        </p>
      ) : (
        <>
          <p className="max-w-[640px] text-text-secondary">
            Read by the Chrome extension, so they follow you across workspaces. Open your LinkedIn analytics and SSI pages with the extension connected to update them.
          </p>
          <dl className="flex flex-wrap gap-x-10 gap-y-4">
            <Figure label="Profile views, 90 days" value={latestProfileViews} />
            <Figure label="Search appearances, 7 days" value={latestSearchAppearances} />
            <Figure label="Social Selling Index" value={latestSSI} suffix=" of 100" />
          </dl>
        </>
      )}
    </section>
  )
}

function ContentActivityChart({ data }: { data: Array<{ date: string; count: number }> }) {
  if (!data || data.length === 0) {
    return null
  }

  return (
    <section aria-labelledby="by-day" className="space-y-3">
      <h2 id="by-day" className="text-xl font-semibold text-text-primary">Posts by day</h2>
      <div role="img" aria-label={`Posts published each day. ${data.reduce((n, d) => n + d.count, 0)} in all.`}>
        <ResponsiveContainer width="100%" height={220}>
          <AreaChart data={data}>
            <CartesianGrid stroke="var(--olli-color-border-subtle)" vertical={false} />
            <XAxis
              dataKey="date"
              tickFormatter={(v) => {
                const d = new Date(v)
                return `${d.getMonth() + 1}/${d.getDate()}`
              }}
              fontSize={12}
            />
            <YAxis allowDecimals={false} fontSize={12} />
            <RechartsTooltip
              labelFormatter={(v) => formatDate(v as string)}
              formatter={(value: number) => [value, 'Posts']}
            />
            <Area type="monotone" dataKey="count" stroke="var(--olli-color-chart-1)" fill="var(--olli-color-chart-2)" />
          </AreaChart>
        </ResponsiveContainer>
      </div>
    </section>
  )
}

function WorkspaceActivity({ data }: { data: NonNullable<Awaited<ReturnType<typeof analyticsApi.get>>> }) {
  const rows = [
    { label: 'Active campaigns', value: formatNumber(data.campaigns.active) },
    { label: 'Posts published', value: formatNumber(data.content.events_published) },
    { label: 'Assets', value: `${formatNumber(data.assets.total)}`, detail: data.assets.total > 0 ? assetPhrase(data.assets.by_type) : undefined },
    { label: 'AI requests', value: formatNumber(data.ai_usage.total_requests) },
    { label: 'AI tokens', value: formatNumber(data.ai_usage.total_tokens) },
    { label: 'AI cost', value: formatCurrency(data.ai_usage.total_cost_cents) },
  ]
  return (
    <section aria-labelledby="workspace-activity" className="space-y-3">
      <h2 id="workspace-activity" className="text-lg font-semibold text-text-primary">Workspace activity</h2>
      <dl className="divide-y divide-border-subtle border-y border-border-subtle text-sm">
        {rows.map((row) => (
          <div key={row.label} className="flex items-baseline justify-between gap-4 py-2.5">
            <dt className="text-text-secondary">{row.label}</dt>
            <dd className="text-right">
              <span className="font-semibold tabular-nums text-text-primary">{row.value}</span>
              {row.detail && <span className="block text-text-secondary">{row.detail}</span>}
            </dd>
          </div>
        ))}
      </dl>
    </section>
  )
}

export default function AnalyticsPage() {
  const { workspaceId } = useWorkspace()
  const [period, setPeriod] = useState('last_30_days')

  const query = useQuery({
    queryKey: ['analytics', workspaceId, period],
    queryFn: () => analyticsApi.get(workspaceId, period),
    enabled: !!workspaceId,
  })

  const postAnalytics = usePostAnalytics(period)
  const employeeReach = useEmployeeReach(period)

  const data = query.data
  const postData = postAnalytics.data
  const rows = postData ? networkRows(postData.networks ?? [], postData.coverage ?? []) : []
  const sentence = postData
    ? analyticsSentence(reachReadings(rows), postData.total_impressions)
    : 'How your posts are doing on each network.'

  return (
    <div className="space-y-8">
      <PageHeader
        title="Analytics"
        description={sentence}
        className="mb-0"
        action={
          <>
            <SideColumnToggle page="analytics" />
            <Select value={period} onValueChange={setPeriod}>
              <SelectTrigger className="w-44" aria-label="Period">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {PERIOD_OPTIONS.map((o) => (
                  <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </>
        }
      />

      {query.isLoading || postAnalytics.isLoading ? (
        <p className="text-text-tertiary">Loading analytics…</p>
      ) : !data ? (
        <p className="text-text-secondary">No analytics for this period yet.</p>
      ) : (
        <SideColumnLayout page="analytics" sideLabel="Workspace activity" side={<WorkspaceActivity data={data} />}>
          <div className="space-y-12">
            {postData && <KeyFigures totals={postData} period={period} />}

            {postData && (
              <section aria-labelledby="by-network" className="space-y-3">
                <h2 id="by-network" className="text-xl font-semibold text-text-primary">By network</h2>
                <NetworkBreakdown networks={postData.networks ?? []} coverage={postData.coverage ?? []} />
              </section>
            )}

            {postData?.posts && postData.posts.length > 0 && (
              <section aria-labelledby="by-post" className="space-y-3">
                <h2 id="by-post" className="text-xl font-semibold text-text-primary">By post</h2>
                <ByPost
                  posts={postData.posts}
                  unavailable={new Map((postData.coverage ?? []).map((c) => [c.platform, new Set(c.unavailable)]))}
                />
              </section>
            )}

            {employeeReach.data && <EmployeeReach entries={employeeReach.data} />}

            <ContentActivityChart data={data.content_by_day} />

            <ExtensionMetricsSection />
          </div>
        </SideColumnLayout>
      )}
    </div>
  )
}
