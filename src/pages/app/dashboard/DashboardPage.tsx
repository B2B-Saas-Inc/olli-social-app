import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { PlusIcon } from '@olli-social/icons/react'
import { useWorkspace } from '@/hooks/useWorkspace'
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
import { LastThirtyDays, NeedsAttention, PublishedRecently, ReadyToShare, RecentCampaigns, YourWeek } from './DashboardBlocks'

// Spec 5.1: Needs attention first, then Ready to share and Published recently.
// The side column holds Your week, the last 30 days as a list, and recent campaigns.
export default function DashboardPage() {
  const { workspaceId } = useWorkspace()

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

  const analytics = analyticsQuery.data
  const campaigns = campaignsQuery.data?.campaigns || []

  if (!workspaceId) return <LoadingSpinner />

  const published = analytics?.content?.events_published
  const sentence = dashboard
    ? attentionSentence(dashboard.needs_attention, new Date())
    : published != null
      ? `${counted(published, 'post').replace(/^./, (c) => c.toUpperCase())} published in the last 30 days.`
      : 'Your workspace at a glance.'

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

      <SideColumnLayout
        page="dashboard"
        sideLabel={dashboard ? 'Your week' : 'Last 30 days'}
        side={
          <div className="space-y-12">
            {dashboard && <YourWeek dashboard={dashboard} />}
            <LastThirtyDays
              rows={[
                { label: 'Content published', value: analytics?.content?.events_published },
                { label: 'Active campaigns', value: analytics?.campaigns?.active },
                { label: 'Active members', value: analytics?.workspace?.active_members },
                { label: 'AI requests', value: analytics?.ai_usage?.total_requests },
              ]}
            />
            <RecentCampaigns campaigns={campaigns} loading={campaignsQuery.isLoading} />
          </div>
        }
      >
        <div className="space-y-12">
          {dashboard && <NeedsAttention attention={dashboard.needs_attention} />}
          {dashboard && dashboard.ready_to_share.length > 0 && <ReadyToShare workspaceId={workspaceId} items={dashboard.ready_to_share} />}
          {analyticsOn && postAnalytics.data && <PublishedRecently posts={postAnalytics.data.posts ?? []} />}
        </div>
      </SideColumnLayout>
    </div>
  )
}
