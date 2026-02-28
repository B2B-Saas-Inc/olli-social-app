import { useQuery } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { Megaphone, Users, FileText, BarChart3, Plus, ArrowRight, CheckCircle, Circle } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { campaignsApi } from '@/api/campaigns'
import { analyticsApi } from '@/api/analytics'
import { notificationsApi } from '@/api/notifications'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { formatRelative, statusColor } from '@/lib/utils'

export default function DashboardPage() {
const { workspaceId, workspaceSlug } = useWorkspace()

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

const notificationsQuery = useQuery({
queryKey: ['notifications', workspaceId, { per_page: 5 }],
queryFn: () => notificationsApi.list(workspaceId, { per_page: 5 }),
enabled: !!workspaceId,
})

const analytics = analyticsQuery.data
const campaigns = campaignsQuery.data?.campaigns || []
const notifications = notificationsQuery.data?.notifications || []

if (!workspaceId) return <LoadingSpinner />

const stats = [
{ label: 'Active Campaigns', value: analytics?.campaigns?.active ?? '--', icon: Megaphone, color: 'text-indigo-600 bg-indigo-100' },
{ label: 'Content Published', value: analytics?.content?.events_published ?? '--', icon: BarChart3, color: 'text-green-600 bg-green-100' },
{ label: 'Active Members', value: analytics?.workspace?.active_members ?? '--', icon: Users, color: 'text-blue-600 bg-blue-100' },
{ label: 'AI Requests', value: analytics?.ai_usage?.total_requests ?? '--', icon: FileText, color: 'text-purple-600 bg-purple-100' },
]

return (
<div>
<PageHeader
title="Dashboard"
description="Welcome back! Here is an overview of your workspace."
action={
<div className="flex gap-2">
<Button asChild variant="outline">
<Link to={`/app/${workspaceSlug}/compose`}>
<Plus className="mr-2 h-4 w-4" /> New Draft
</Link>
</Button>
<Button asChild>
<Link to={`/app/${workspaceSlug}/campaigns`}>
<Plus className="mr-2 h-4 w-4" /> New Campaign
</Link>
</Button>
</div>
}
/>

  {/* Stats cards */}  
  <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-4 mb-8">  
    {stats.map((stat) => (  
      <Card key={stat.label}>  
        <CardContent className="p-6">  
          <div className="flex items-center justify-between">  
            <div>  
              <p className="text-sm font-medium text-muted-foreground">{stat.label}</p>  
              <p className="text-3xl font-bold mt-1">{stat.value}</p>  
            </div>  
            <div className={`flex h-12 w-12 items-center justify-center rounded-lg ${stat.color}`}>  
              <stat.icon className="h-6 w-6" />  
            </div>  
          </div>  
        </CardContent>  
      </Card>  
    ))}  
  </div>

  <div className="grid gap-6 lg:grid-cols-2">  
    {/* Recent Campaigns */}  
    <Card>  
      <CardHeader className="flex flex-row items-center justify-between">  
        <CardTitle className="text-lg">Recent Campaigns</CardTitle>  
        <Button variant="ghost" size="sm" asChild>  
          <Link to={`/app/${workspaceSlug}/campaigns`}>  
            View all <ArrowRight className="ml-1 h-4 w-4" />  
          </Link>  
        </Button>  
      </CardHeader>  
      <CardContent>  
        {campaignsQuery.isLoading ? (  
          <LoadingSpinner size="sm" />  
        ) : campaigns.length === 0 ? (  
          <p className="text-sm text-muted-foreground py-4 text-center">No campaigns yet</p>  
        ) : (  
          <div className="space-y-3">  
            {campaigns.map((campaign) => (  
              <Link  
                key={campaign.id}  
                to={`/app/${workspaceSlug}/campaigns`}  
                className="flex items-center justify-between rounded-lg border p-3 hover:bg-muted/50 transition-colors"  
              >  
                <div>  
                  <p className="font-medium text-sm">{campaign.title}</p>  
                  <p className="text-xs text-muted-foreground">  
                    {campaign.assigned_user_count} members assigned  
                  </p>  
                </div>  
                <Badge variant="secondary" className={statusColor(campaign.status)}>  
                  {campaign.status}  
                </Badge>  
              </Link>  
            ))}  
          </div>  
        )}  
      </CardContent>  
    </Card>

    {/* Recent Notifications */}  
    <Card>  
      <CardHeader className="flex flex-row items-center justify-between">  
        <CardTitle className="text-lg">Recent Notifications</CardTitle>  
      </CardHeader>  
      <CardContent>  
        {notificationsQuery.isLoading ? (  
          <LoadingSpinner size="sm" />  
        ) : notifications.length === 0 ? (  
          <p className="text-sm text-muted-foreground py-4 text-center">No notifications</p>  
        ) : (  
          <div className="space-y-3">  
            {notifications.slice(0, 5).map((n) => (  
              <div key={n.id} className="flex items-start gap-3 rounded-lg border p-3">  
                {n.read ? (  
                  <CheckCircle className="h-5 w-5 text-muted-foreground mt-0.5 shrink-0" />  
                ) : (  
                  <Circle className="h-5 w-5 text-primary mt-0.5 shrink-0" />  
                )}  
                <div className="min-w-0">  
                  <p className="text-sm font-medium">{n.title}</p>  
                  {n.body && <p className="text-xs text-muted-foreground line-clamp-1">{n.body}</p>}  
                  <p className="text-xs text-muted-foreground mt-1">{formatRelative(n.created_at)}</p>  
                </div>  
              </div>  
            ))}  
          </div>  
        )}  
      </CardContent>  
    </Card>  
  </div>  
</div>  
)
}

