import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import {
  BarChart3, TrendingUp, Heart, Share2, Eye, Target,
  FileText, Image, Cpu, DollarSign, Zap,
  Users, Chrome, ArrowUpRight, ArrowDownRight, ExternalLink,
} from 'lucide-react'
import {
  BarChart, Bar, XAxis, YAxis, CartesianGrid, Tooltip as RechartsTooltip,
  ResponsiveContainer, PieChart, Pie, Cell, Legend,
  AreaChart, Area,
} from 'recharts'
import { useWorkspace } from '@/hooks/useWorkspace'
import { analyticsApi, type AnalyticsData } from '@/api/analytics'
import { usePostAnalytics, useEmployeeReach, useExtensionSnapshots, useExtensionToken } from '@/hooks/useAnalytics'
import type { PostAnalyticsEntry, PostAnalyticsSummary } from '@/types/analytics'
import { NetworkBreakdown, networkName } from './NetworkBreakdown'
import { EmployeeReach } from './EmployeeReach'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { cn, formatNumber, formatCurrency, formatDate } from '@/lib/utils'

const PERIOD_OPTIONS = [
  { value: 'last_7_days', label: 'Last 7 Days' },
  { value: 'last_30_days', label: 'Last 30 Days' },
  { value: 'current_month', label: 'This Month' },
  { value: 'last_month', label: 'Last Month' },
  { value: 'last_90_days', label: 'Last 90 Days' },
]

const PIE_COLORS = ['#3b82f6', '#10b981', '#f59e0b', '#ef4444', '#8b5cf6', '#ec4899', '#06b6d4', '#84cc16']

function OverviewCard({ title, value, icon: Icon, color, delta, deltaLabel }: {
  title: string
  value: string | number
  icon: React.ElementType
  color: string
  delta?: number | null
  deltaLabel?: string
}) {
  return (
    <Card>
      <CardContent className="p-5">
        <div className="flex items-center justify-between">
          <div>
            <p className="text-sm text-muted-foreground">{title}</p>
            <p className="text-2xl font-bold mt-1">{typeof value === 'number' ? formatNumber(value) : value}</p>
            {delta != null && (
              <div className={cn('flex items-center gap-1 mt-1 text-xs', delta >= 0 ? 'text-green-600' : 'text-red-600')}>
                {delta >= 0 ? <ArrowUpRight className="h-3 w-3" /> : <ArrowDownRight className="h-3 w-3" />}
                <span>{delta >= 0 ? '+' : ''}{formatNumber(delta)} {deltaLabel}</span>
              </div>
            )}
          </div>
          <div className={cn('flex h-10 w-10 items-center justify-center rounded-lg', color)}>
            <Icon className="h-5 w-5" />
          </div>
        </div>
      </CardContent>
    </Card>
  )
}

function PostPerformanceTable({ posts, unavailable }: {
  posts: PostAnalyticsEntry[]
  /** Metrics each network does not report, by platform. */
  unavailable: Map<string, Set<string>>
}) {
  if (!posts || posts.length === 0) return null

  // A dash, not zero, for numbers never read or not reported by the network.
  const figure = (post: PostAnalyticsEntry, metric: string, value: number) => {
    const missing = unavailable.get(post.platform) ?? new Set<string>()
    const unread = post.platform !== 'linkedin' && !post.synced_at
    const notReported = metric === 'impressions' ? missing.has('impressions') && missing.has('views') : missing.has(metric)
    return unread || notReported ? '—' : formatNumber(value)
  }

  const sorted = [...posts].sort((a, b) => b.impressions - a.impressions)

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Post Performance</CardTitle>
      </CardHeader>
      <CardContent>
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b text-left">
                <th className="pb-2 font-medium text-muted-foreground">Post</th>
                <th className="pb-2 font-medium text-muted-foreground">Network</th>
                <th className="pb-2 font-medium text-muted-foreground">Published</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Impressions / views</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Likes</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Comments</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Shares</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Eng. Rate</th>
              </tr>
            </thead>
            <tbody>
              {sorted.map((post) => (
                <tr key={post.id} className="border-b last:border-0 hover:bg-muted/50">
                  <td className="py-3 max-w-[250px] truncate">
                    {post.url ? (
                      <a href={post.url} target="_blank" rel="noreferrer" className="inline-flex items-center gap-1 hover:underline">
                        <span className="truncate">{post.content_preview}</span>
                        <ExternalLink className="h-3 w-3 shrink-0 text-muted-foreground" />
                      </a>
                    ) : post.content_preview}
                  </td>
                  <td className="py-3">
                    <Badge variant="secondary" className="text-xs">{networkName(post.platform)}</Badge>
                  </td>
                  <td className="py-3 text-muted-foreground whitespace-nowrap">
                    {formatDate(post.published_at)}
                  </td>
                  <td className="py-3 text-right font-medium">{figure(post, 'impressions', post.impressions)}</td>
                  <td className="py-3 text-right">{figure(post, 'likes', post.likes)}</td>
                  <td className="py-3 text-right">{figure(post, 'comments', post.comments)}</td>
                  <td className="py-3 text-right">{figure(post, 'shares', post.shares)}</td>
                  <td className="py-3 text-right">{post.impressions > 0 ? `${post.engagement_rate.toFixed(2)}%` : '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </CardContent>
    </Card>
  )
}

function ExtensionMetricsSection() {
  const { token } = useExtensionToken()
  const { data: profileViews } = useExtensionSnapshots('profile_views')
  const { data: searchAppearances } = useExtensionSnapshots('search_appearances')
  const { data: ssiSnapshots } = useExtensionSnapshots('ssi_score')

  const hasReadings = !!(profileViews?.length || searchAppearances?.length || ssiSnapshots?.length)
  if (!token && !hasReadings) {
    return (
      <Card>
        <CardContent className="p-8 text-center">
          <Chrome className="h-10 w-10 text-muted-foreground/40 mx-auto mb-3" />
          <h3 className="font-semibold mb-1">Connect Chrome Extension</h3>
          <p className="text-sm text-muted-foreground mb-4">
            Install the Olli Chrome extension to track profile views, search appearances, and your SSI score.
          </p>
          <Button variant="outline" asChild>
            <a href="/settings?tab=integrations">Set Up Extension</a>
          </Button>
        </CardContent>
      </Card>
    )
  }

  const latestProfileViews = profileViews?.[0]?.data?.count as number | undefined
  const latestSearchAppearances = searchAppearances?.[0]?.data?.count as number | undefined
  const latestSSI = ssiSnapshots?.[0]?.data?.score as number | undefined

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-2">
        <h3 className="font-semibold text-lg">Extension Insights</h3>
        <Badge variant="secondary" className="bg-green-100 text-green-700 text-xs">
          Via Chrome Extension
        </Badge>
      </div>
      <p className="text-sm text-muted-foreground">Your personal readings appear across workspaces. Open your LinkedIn analytics and SSI pages with the extension connected. A dash means no reading yet, not zero.</p>
      <div className="grid gap-4 sm:grid-cols-3">
        <OverviewCard
          title="Profile Views (90d)"
          value={latestProfileViews ?? '--'}
          icon={Users}
          color="bg-indigo-100 text-indigo-600"
        />
        <OverviewCard
          title="Search Appearances (7d)"
          value={latestSearchAppearances ?? '--'}
          icon={Eye}
          color="bg-teal-100 text-teal-600"
        />
        <OverviewCard
          title="SSI Score"
          value={latestSSI != null ? `${latestSSI}/100` : '--'}
          icon={Target}
          color="bg-orange-100 text-orange-600"
        />
      </div>
    </div>
  )
}

function SocialPerformanceSection({ totals }: { totals: PostAnalyticsSummary }) {
  return (
    <div className="space-y-4">
      <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
        <OverviewCard
          title="Impressions / views"
          value={totals.total_impressions}
          icon={Eye}
          color="bg-blue-100 text-blue-600"
        />
        <OverviewCard
          title="Total Engagement"
          value={totals.total_engagement}
          icon={Heart}
          color="bg-pink-100 text-pink-600"
        />
        <OverviewCard
          title="Engagement Rate"
          value={`${totals.engagement_rate.toFixed(2)}%`}
          icon={BarChart3}
          color="bg-green-100 text-green-600"
        />
        <OverviewCard
          title="Total Shares"
          value={totals.total_shares}
          icon={Share2}
          color="bg-purple-100 text-purple-600"
        />
      </div>
      <NetworkBreakdown networks={totals.networks ?? []} coverage={totals.coverage ?? []} />
    </div>
  )
}

function ContentActivityChart({ data }: { data: Array<{ date: string; count: number }> }) {
  if (!data || data.length === 0) {
    return (
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Content Activity</CardTitle>
        </CardHeader>
        <CardContent>
          <p className="text-sm text-muted-foreground text-center py-8">
            No content activity data for this period.
          </p>
        </CardContent>
      </Card>
    )
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Content Activity</CardTitle>
      </CardHeader>
      <CardContent>
        <ResponsiveContainer width="100%" height={300}>
          <AreaChart data={data}>
            <CartesianGrid strokeDasharray="3 3" vertical={false} />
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
            <Area type="monotone" dataKey="count" stroke="#3b82f6" fill="#3b82f680" />
          </AreaChart>
        </ResponsiveContainer>
      </CardContent>
    </Card>
  )
}

function TopPostsTable({ posts }: { posts: AnalyticsData['top_posts'] }) {
  if (!posts || posts.length === 0) return null

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Top Performing Posts</CardTitle>
      </CardHeader>
      <CardContent>
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b text-left">
                <th className="pb-2 font-medium text-muted-foreground">Post Title</th>
                <th className="pb-2 font-medium text-muted-foreground">Platform</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Impressions</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Engagement</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Date</th>
              </tr>
            </thead>
            <tbody>
              {posts.map((post) => (
                <tr key={post.id} className="border-b last:border-0">
                  <td className="py-3 max-w-[200px] truncate">{post.title}</td>
                  <td className="py-3">
                    <Badge variant="secondary" className="text-xs capitalize">
                      {post.platform}
                    </Badge>
                  </td>
                  <td className="py-3 text-right">{formatNumber(post.impressions)}</td>
                  <td className="py-3 text-right">{post.engagement_rate.toFixed(2)}%</td>
                  <td className="py-3 text-right text-muted-foreground">
                    {formatDate(post.scheduled_for)}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      </CardContent>
    </Card>
  )
}

function AIUsageSection({ tokensUsed, costCents, usageByFeature }: {
  tokensUsed: number
  costCents: number
  usageByFeature: Record<string, number>
}) {
  const chartData = Object.entries(usageByFeature || {}).map(([feature, count]) => ({
    feature: feature.replace(/_/g, ' ').replace(/\b\w/g, (l) => l.toUpperCase()),
    count,
  }))

  return (
    <div className="space-y-4">
      <h3 className="font-semibold text-lg">AI Usage</h3>
      <div className="grid gap-4 sm:grid-cols-2">
        <OverviewCard
          title="Total Tokens Used"
          value={tokensUsed}
          icon={Cpu}
          color="bg-indigo-100 text-indigo-600"
        />
        <OverviewCard
          title="Total Cost"
          value={formatCurrency(costCents)}
          icon={DollarSign}
          color="bg-amber-100 text-amber-600"
        />
      </div>
      {chartData.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">AI Usage by Feature</CardTitle>
          </CardHeader>
          <CardContent>
            <ResponsiveContainer width="100%" height={300}>
              <BarChart data={chartData} layout="vertical">
                <CartesianGrid strokeDasharray="3 3" horizontal={false} />
                <XAxis type="number" allowDecimals={false} fontSize={12} />
                <YAxis type="category" dataKey="feature" width={120} fontSize={12} />
                <RechartsTooltip formatter={(value: number) => [formatNumber(value), 'Requests']} />
                <Bar dataKey="count" fill="#6366f1" radius={[0, 4, 4, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </CardContent>
        </Card>
      )}
    </div>
  )
}

function AssetBreakdownSection({ assetsByType }: { assetsByType: Record<string, number> }) {
  const chartData = Object.entries(assetsByType || {}).map(([type, count]) => ({
    name: type.replace(/_/g, ' ').replace(/\b\w/g, (l) => l.toUpperCase()),
    value: count,
  }))

  if (chartData.length === 0) return null

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Asset Breakdown</CardTitle>
      </CardHeader>
      <CardContent>
        <ResponsiveContainer width="100%" height={300}>
          <PieChart>
            <Pie
              data={chartData}
              cx="50%"
              cy="50%"
              labelLine={false}
              label={({ name, percent }) => `${name} (${(percent * 100).toFixed(0)}%)`}
              outerRadius={100}
              dataKey="value"
            >
              {chartData.map((_, index) => (
                <Cell key={`cell-${index}`} fill={PIE_COLORS[index % PIE_COLORS.length]} />
              ))}
            </Pie>
            <RechartsTooltip formatter={(value: number) => [formatNumber(value), 'Assets']} />
            <Legend />
          </PieChart>
        </ResponsiveContainer>
      </CardContent>
    </Card>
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

  return (
    <div className="space-y-8">
      <PageHeader
        title="Analytics"
        description="Track your workspace performance and engagement"
        action={
          <Select value={period} onValueChange={setPeriod}>
            <SelectTrigger className="w-44">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {PERIOD_OPTIONS.map((o) => (
                <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>
              ))}
            </SelectContent>
          </Select>
        }
      />

      {query.isLoading ? (
        <LoadingSpinner />
      ) : !data ? (
        <Card>
          <CardContent className="p-8 text-center text-muted-foreground">
            No analytics data available for this period.
          </CardContent>
        </Card>
      ) : (
        <>
          {/* Section 1: Key Metrics (enhanced with EMV + follower delta) */}
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <OverviewCard
              title="Impressions / views"
              value={postData?.total_impressions ?? data.linkedin?.total_impressions ?? 0}
              icon={Eye}
              color="bg-blue-100 text-blue-600"
            />
            <OverviewCard
              title="Earned Media Value"
              value={postData?.emv_usd != null
                ? `$${formatNumber(Math.round(postData.emv_usd))}`
                : '$0'
              }
              icon={DollarSign}
              color="bg-emerald-100 text-emerald-600"
            />
            <OverviewCard
              title="Followers"
              value={postData?.follower_count ?? '—'}
              icon={Users}
              color="bg-indigo-100 text-indigo-600"
              delta={postData?.follower_delta}
              deltaLabel="vs 30d ago"
            />
            <OverviewCard
              title="Engagement Rate"
              value={`${(postData?.engagement_rate ?? data.linkedin?.engagement_rate ?? 0).toFixed(2)}%`}
              icon={TrendingUp}
              color="bg-green-100 text-green-600"
            />
          </div>

          {/* Section 2: Social Performance, every network */}
          {postData && (
            <div className="space-y-4">
              <h3 className="font-semibold text-lg">Social Performance</h3>
              <SocialPerformanceSection totals={postData} />
            </div>
          )}

          {/* Section 2b: Each member's reach on their personal LinkedIn posts */}
          {employeeReach.data && <EmployeeReach entries={employeeReach.data} />}

          {/* Section 3: Post Performance Table */}
          {postData?.posts && postData.posts.length > 0 && (
            <PostPerformanceTable
              posts={postData.posts}
              unavailable={new Map((postData.coverage ?? []).map((c) => [c.platform, new Set(c.unavailable)]))}
            />
          )}

          {/* Section 4: Content Activity */}
          <ContentActivityChart data={data.content_by_day} />

          {/* Section 5: Extension-sourced Metrics */}
          <ExtensionMetricsSection />

          {/* Section 6: Top Posts (legacy) */}
          <TopPostsTable posts={data.top_posts} />

          {/* Section 7: Overview cards */}
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
            <OverviewCard
              title="Active Campaigns"
              value={data.campaigns.active}
              icon={Target}
              color="bg-blue-100 text-blue-600"
            />
            <OverviewCard
              title="Content Published"
              value={data.content.events_published}
              icon={FileText}
              color="bg-green-100 text-green-600"
            />
            <OverviewCard
              title="Assets"
              value={data.assets.total}
              icon={Image}
              color="bg-amber-100 text-amber-600"
            />
            <OverviewCard
              title="AI Requests"
              value={data.ai_usage.total_requests}
              icon={Zap}
              color="bg-purple-100 text-purple-600"
            />
          </div>

          {/* Section 8: AI Usage */}
          <AIUsageSection
            tokensUsed={data.ai_usage.total_tokens}
            costCents={data.ai_usage.total_cost_cents}
            usageByFeature={{}}
          />

          {/* Section 9: Asset Breakdown */}
          <AssetBreakdownSection assetsByType={data.assets.by_type} />
        </>
      )}
    </div>
  )
}
