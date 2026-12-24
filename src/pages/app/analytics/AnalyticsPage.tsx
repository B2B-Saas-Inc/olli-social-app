import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { ArrowDown, ArrowUp } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { analyticsApi } from '@/api/analytics'
import { usePostAnalytics, useEmployeeReach, useExtensionSnapshots, useExtensionToken } from '@/hooks/useAnalytics'
import type { PostAnalyticsSummary } from '@/types/analytics'
import { networkRows, reachReadings } from '@/lib/networkRows'
import { DayChart } from './DayChart'
import { EmployeeReach } from './EmployeeReach'
import { NetworkBreakdown } from './NetworkBreakdown'
import { PostTable } from './PostTable'
import { PageHeader } from '@/components/shared/PageHeader'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { cn, formatNumber, formatCurrency } from '@/lib/utils'
import { change } from '@/utils/analyticsDays'
import { analyticsSentence, assetPhrase, periodPhrase } from '@/utils/tabSentences'

const PERIOD_OPTIONS = [
  { value: 'last_7_days', label: 'Last 7 days' },
  { value: 'last_30_days', label: 'Last 30 days' },
  { value: 'current_month', label: 'This month' },
  { value: 'last_month', label: 'Last month' },
  { value: 'last_90_days', label: 'Last 90 days' },
]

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

/** How a figure moved against the period before it. An arrow and words, so it never rests on colour. */
function Change({ now, before }: { now: number; before: number | null | undefined }) {
  const moved = change(now, before)
  if (!moved) return null
  if (moved.direction === 'same') return <span className="text-sm text-text-secondary">No change</span>
  const Icon = moved.direction === 'up' ? ArrowUp : ArrowDown
  return (
    <span className={cn('inline-flex items-center gap-0.5 text-sm font-medium', moved.direction === 'up' ? 'text-status-positive-text' : 'text-status-negative-text')}>
      <Icon className="h-3.5 w-3.5" aria-hidden />
      <span className="sr-only">{moved.direction === 'up' ? 'Up' : 'Down'} </span>{formatNumber(moved.percent)}%
    </span>
  )
}

function Stat({ label, value, children }: { label: string; value: string | null; children?: React.ReactNode }) {
  return (
    <div className="min-w-0 px-6 py-4">
      <dt className="text-sm text-text-secondary">{label}</dt>
      <dd className="mt-1 flex flex-wrap items-baseline gap-x-2">
        {value == null ? <span className="text-text-secondary">No reading</span> : <span className="text-2xl font-semibold tabular-nums text-text-primary">{value}</span>}
        {children}
      </dd>
    </div>
  )
}

/** The leading figure beside the days that earned it, then each other metric once (spec 5.5). */
function Overview({ totals, period }: { totals: PostAnalyticsSummary; period: string }) {
  const before = totals.previous_period
  const delta = totals.follower_delta
  const published = (totals.networks ?? []).reduce((sum, network) => sum + network.posts, 0)
  return (
    <div className="rounded-lg border border-border-subtle bg-surface-raised">
      <div className="grid gap-8 p-6 lg:grid-cols-[minmax(200px,1fr)_minmax(0,3fr)]">
        <div className="flex flex-col justify-center gap-2">
          <p className="text-6xl font-bold leading-none tracking-tight tabular-nums text-text-primary">{formatNumber(totals.total_impressions)}</p>
          <p className="text-text-secondary">impressions and views {periodPhrase(period)}</p>
          <p className="flex flex-wrap items-center gap-x-2 text-sm text-text-secondary">
            <Change now={totals.total_impressions} before={before?.total_impressions} />
            {before && change(totals.total_impressions, before.total_impressions) && <span>from {formatNumber(before.total_impressions)} the period before</span>}
          </p>
        </div>
        <div className="min-w-0">
          <DayChart posts={totals.posts} period={period} />
          {published > totals.posts.length && <p className="mt-2 text-sm text-text-secondary">The chart and the post table cover the latest {totals.posts.length} of {formatNumber(published)} posts.</p>}
        </div>
      </div>
      <dl className="grid grid-cols-2 border-t border-border-subtle md:grid-cols-3 xl:grid-cols-5 xl:divide-x xl:divide-border-subtle">
        <Stat label="Engagement" value={formatNumber(totals.total_engagement)}><Change now={totals.total_engagement} before={before?.total_engagement} /></Stat>
        <Stat label="Engagement rate" value={`${totals.engagement_rate.toFixed(2)}%`}><Change now={totals.engagement_rate} before={before?.engagement_rate} /></Stat>
        <Stat label="Shares" value={formatNumber(totals.total_shares)}><Change now={totals.total_shares} before={before?.total_shares} /></Stat>
        <Stat label="Followers" value={totals.follower_count == null ? null : formatNumber(totals.follower_count)}>
          {delta != null && delta !== 0 && <span className="text-sm text-text-secondary">{delta > 0 ? 'up' : 'down'} {formatNumber(Math.abs(delta))} in 30 days</span>}
        </Stat>
        <Stat label="Earned media value" value={`$${formatNumber(Math.round(totals.emv_usd ?? 0))}`} />
      </dl>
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
      <h2 id="workspace-activity" className="text-xl font-semibold text-text-primary">Workspace activity</h2>
      <dl className="grid grid-cols-2 gap-x-10 gap-y-4 sm:grid-cols-3">
        {rows.map((row) => (
          <div key={row.label}>
            <dt className="text-sm text-text-secondary">{row.label}</dt>
            <dd className="text-2xl font-semibold tabular-nums text-text-primary">
              {row.value}
              {row.detail && <span className="block text-sm font-normal text-text-secondary">{row.detail}</span>}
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
        <div className="space-y-12">
          {postData && <Overview totals={postData} period={period} />}

          {postData && (
            <section aria-labelledby="by-network" className="space-y-3">
              <h2 id="by-network" className="text-xl font-semibold text-text-primary">By network</h2>
              <NetworkBreakdown networks={postData.networks ?? []} coverage={postData.coverage ?? []} />
            </section>
          )}

          {postData?.posts && postData.posts.length > 0 && (
            <section aria-labelledby="by-post" className="space-y-3">
              <h2 id="by-post" className="text-xl font-semibold text-text-primary">By post</h2>
              <PostTable
                workspaceId={workspaceId}
                posts={postData.posts}
                unavailable={new Map((postData.coverage ?? []).map((c) => [c.platform, new Set(c.unavailable)]))}
              />
            </section>
          )}

          {employeeReach.data && <EmployeeReach entries={employeeReach.data} />}

          <div className="grid gap-x-16 gap-y-10 border-t border-border-subtle pt-8 lg:grid-cols-2">
            <ExtensionMetricsSection />
            <WorkspaceActivity data={data} />
          </div>
        </div>
      )}
    </div>
  )
}
