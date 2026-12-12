import { useMemo } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { PlusIcon } from '@olli-social/icons/react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { calendarApi } from '@/api/calendar'
import { campaignsApi } from '@/api/campaigns'
import { analyticsApi } from '@/api/analytics'
import { PageHeader } from '@/components/shared/PageHeader'
import { SideColumnLayout, SideColumnToggle } from '@/components/layout/SideColumn'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'
import { goalsApi } from '@/api/goals'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { usePostAnalytics } from '@/hooks/useAnalytics'
import { attentionSentence } from '@/utils/goals'
import { counted } from '@/utils/tabSentences'
import { upcomingByDay } from '@/utils/scheduledPosts'
import { MetricsGallery, NeedsAttention, PublishedRecently, ReadyToShare, RecentCampaigns, ScheduledFeed, YourWeek, type Metric } from './DashboardBlocks'

// Under the header, the last 30 days as a gallery of tiles. Then Needs attention
// (drafts have their own page), Ready to share, Scheduled and Published recently.
// The side column holds Your week and recent campaigns.
export default function DashboardPage() {
  const { workspace, workspaceId } = useWorkspace()
  const timeZone = workspace?.time_zone || 'UTC'

  const campaignsQuery = useQuery({
    queryKey: ['campaigns', workspaceId, { per_page: 5 }],
    queryFn: () => campaignsApi.list(workspaceId, { per_page: 5 }),
    enabled: !!workspaceId,
  })

  const analyticsQuery = useQuery({
    queryKey: ['analytics', workspaceId, 'last_30_days'],
    queryFn: () => analyticsApi.get(workspaceId, 'last_30_days'),
    enabled: !!workspaceId,
  })

  // Published recently reads post analytics, which come with the analytics module.
  const analyticsOn = useModuleFlag('analytics')
  const postAnalytics = usePostAnalytics('last_30_days', { enabled: analyticsOn })

  // Needs attention, Ready to share and Your week come with the goals module (spec 10).
  const goalsOn = useModuleFlag('goals')
  const dashboardQuery = useQuery({
    queryKey: ['goals', workspaceId, 'dashboard'],
    queryFn: () => goalsApi.dashboard(workspaceId),
    enabled: !!workspaceId && goalsOn,
  })
  const dashboard = goalsOn ? dashboardQuery.data : undefined

  // The next scheduled posts: ninety days ahead is far past the ten that are shown.
  const scheduledQuery = useQuery({
    queryKey: ['calendar_events', workspaceId, 'dashboard-scheduled'],
    queryFn: () => {
      const from = new Date()
      return calendarApi.list(workspaceId, {
        status: 'scheduled',
        start_date: from.toISOString(),
        end_date: new Date(from.getTime() + 90 * 86_400_000).toISOString(),
        per_page: 50,
      })
    },
    enabled: !!workspaceId,
  })
  const scheduled = useMemo(
    () => upcomingByDay(scheduledQuery.data?.events ?? [], new Date(), timeZone, 10),
    [scheduledQuery.data, timeZone],
  )

  const analytics = analyticsQuery.data
  const campaigns = campaignsQuery.data?.campaigns || []

  if (!workspaceId) return <LoadingSpinner />

  const published = analytics?.content?.events_published
  const sentence = dashboard
    ? attentionSentence(dashboard.needs_attention, new Date(), { drafts: false })
    : published != null
      ? `${counted(published, 'post').replace(/^./, (c) => c.toUpperCase())} published in the last 30 days.`
      : 'Your workspace at a glance.'

  const totals = analyticsOn ? postAnalytics.data : undefined
  const before = analytics?.previous_period
  const totalsBefore = totals?.previous_period
  // Each figure against the 30 days before. Active campaigns and members are
  // counts of now with no history behind them, so they carry no comparison.
  // More AI requests is neither good nor bad news, so that change stays grey.
  const metrics: Metric[] = [
    { label: 'Posts published', value: published, previous: before?.content?.events_published, riseIsGood: true, to: analyticsOn ? '/analytics' : undefined, detail: 'Last 30 days' },
    { label: 'Impressions', value: totals?.total_impressions, previous: totalsBefore?.total_impressions, riseIsGood: true, to: analyticsOn ? '/analytics' : undefined, detail: 'Impressions and views' },
    { label: 'Engagement', value: totals?.total_engagement, previous: totalsBefore?.total_engagement, riseIsGood: true, to: analyticsOn ? '/analytics' : undefined, detail: 'Likes, comments and shares' },
    { label: 'Active campaigns', value: analytics?.campaigns?.active, to: '/campaigns', detail: 'Running now' },
    { label: 'Active members', value: analytics?.workspace?.active_members, to: '/settings?tab=team', detail: 'In this workspace' },
    { label: 'AI requests', value: analytics?.ai_usage?.total_requests, previous: before?.ai_usage?.total_requests, detail: 'Last 30 days' },
  ]

  return (
    <div>
      <PageHeader
        title="Dashboard"
        description={sentence}
        action={
          <>
            <SideColumnToggle page="dashboard" />
            {/* Both outlined, so the next action's button is the only filled one (spec 5.1). */}
            <Button asChild variant="outline">
              <Link to="/compose"><PlusIcon className="mr-2 h-4 w-4" aria-hidden /> New draft</Link>
            </Button>
            <Button asChild variant="outline">
              <Link to="/campaigns?new=1"><PlusIcon className="mr-2 h-4 w-4" aria-hidden /> New campaign</Link>
            </Button>
          </>
        }
      />

      <MetricsGallery metrics={metrics} />

      <SideColumnLayout
        page="dashboard"
        sideLabel={dashboard ? 'Your week and recent campaigns' : 'Recent campaigns'}
        side={
          <div className="space-y-12">
            {dashboard && <YourWeek dashboard={dashboard} />}
            <RecentCampaigns campaigns={campaigns} loading={campaignsQuery.isLoading} />
          </div>
        }
      >
        <div className="space-y-12">
          {dashboard && <NeedsAttention attention={dashboard.needs_attention} />}
          {dashboard && dashboard.ready_to_share.length > 0 && <ReadyToShare workspaceId={workspaceId} items={dashboard.ready_to_share} />}
          <ScheduledFeed workspaceId={workspaceId} groups={scheduled} timeZone={timeZone} loading={scheduledQuery.isLoading} failed={scheduledQuery.isError} />
          {analyticsOn && postAnalytics.data && <PublishedRecently posts={postAnalytics.data.posts ?? []} />}
        </div>
      </SideColumnLayout>
    </div>
  )
}
