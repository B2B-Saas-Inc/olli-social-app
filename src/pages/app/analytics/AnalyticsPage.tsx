import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import {
  BarChart3, TrendingUp, Heart, Share2, Eye, Target,
  FileText, Image, Cpu, DollarSign, Zap, Link2,
} from 'lucide-react'
import {
  BarChart, Bar, XAxis, YAxis, CartesianGrid, Tooltip as RechartsTooltip,
  ResponsiveContainer, PieChart, Pie, Cell, Legend,
} from 'recharts'
import { useWorkspace } from '@/hooks/useWorkspace'
import { analyticsApi, type AnalyticsData } from '@/api/analytics'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { cn, formatNumber, formatCurrency, formatDate } from '@/lib/utils'

const PERIOD_OPTIONS = [
  { value: 'last_7_days', label: 'Last 7 Days' },
  { value: 'last_30_days', label: 'Last 30 Days' },
  { value: 'current_month', label: 'This Month' },
  { value: 'last_month', label: 'Last Month' },
  { value: 'last_90_days', label: 'Last 90 Days' },
]

const PIE_COLORS = ['#3b82f6', '#10b981', '#f59e0b', '#ef4444', '#8b5cf6', '#ec4899', '#06b6d4', '#84cc16']

function OverviewCard({ title, value, icon: Icon, color }: {
  title: string
  value: string | number
  icon: React.ElementType
  color: string
}) {
  return (
    <Card>
      <CardContent className="p-5">
        <div className="flex items-center justify-between">
          <div>
            <p className="text-sm text-muted-foreground">{title}</p>
            <p className="text-2xl font-bold mt-1">{typeof value === 'number' ? formatNumber(value) : value}</p>
          </div>
          <div className={cn('flex h-10 w-10 items-center justify-center rounded-lg', color)}>
            <Icon className="h-5 w-5" />
          </div>
        </div>
      </CardContent>
    </Card>
  )
}

function SocialPerformanceSection({ linkedin }: { linkedin: AnalyticsData['linkedin'] }) {
  if (!linkedin) {
    return (
      <Card>
        <CardContent className="p-8 text-center">
          <Link2 className="h-10 w-10 text-muted-foreground/40 mx-auto mb-3" />
          <h3 className="font-semibold mb-1">Connect LinkedIn to see social analytics</h3>
          <p className="text-sm text-muted-foreground mb-4">
            Link your LinkedIn account to track impressions, engagement, and more.
          </p>
          <Button variant="outline" asChild>
            <a href="/settings?tab=integrations">Connect LinkedIn</a>
          </Button>
        </CardContent>
      </Card>
    )
  }

  return (
    <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-4">
      <OverviewCard
        title="Total Impressions"
        value={linkedin.total_impressions}
        icon={Eye}
        color="bg-blue-100 text-blue-600"
      />
      <OverviewCard
        title="Total Engagement"
        value={linkedin.total_likes + linkedin.total_comments + linkedin.total_shares}
        icon={Heart}
        color="bg-pink-100 text-pink-600"
      />
      <OverviewCard
        title="Engagement Rate"
        value={`${linkedin.engagement_rate.toFixed(2)}%`}
        icon={BarChart3}
        color="bg-green-100 text-green-600"
      />
      <OverviewCard
        title="Total Shares"
        value={linkedin.total_shares}
        icon={Share2}
        color="bg-purple-100 text-purple-600"
      />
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
          <BarChart data={data}>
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
            <Bar dataKey="count" fill="#3b82f6" radius={[4, 4, 0, 0]} />
          </BarChart>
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
  const [period, setPeriod] = useState('current_month')

  const query = useQuery({
    queryKey: ['analytics', workspaceId, period],
    queryFn: () => analyticsApi.get(workspaceId, period),
    enabled: !!workspaceId,
  })

  const data = query.data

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
          {/* Section 1: Overview */}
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

          {/* Section 2: Social Performance */}
          <div className="space-y-4">
            <h3 className="font-semibold text-lg">Social Performance</h3>
            <SocialPerformanceSection linkedin={data.linkedin} />
          </div>

          {/* Section 3: Content Activity */}
          <ContentActivityChart data={data.content_by_day} />

          {/* Section 4: Top Posts */}
          <TopPostsTable posts={data.top_posts} />

          {/* Section 5: AI Usage */}
          <AIUsageSection
            tokensUsed={data.ai_usage.total_tokens}
            costCents={data.ai_usage.total_cost_cents}
            usageByFeature={{}}
          />

          {/* Section 6: Asset Breakdown */}
          <AssetBreakdownSection assetsByType={data.assets.by_type} />
        </>
      )}
    </div>
  )
}
