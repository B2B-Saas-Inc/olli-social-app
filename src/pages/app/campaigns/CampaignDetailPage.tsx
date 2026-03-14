import { useState } from 'react'
import { useParams, Link } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { ArrowLeft, UserPlus, Trash2, Pencil, BarChart3, Eye, Heart, DollarSign, Users } from 'lucide-react'
import {
  AreaChart, Area, XAxis, YAxis, CartesianGrid, Tooltip as RechartsTooltip,
  ResponsiveContainer,
} from 'recharts'
import { useWorkspace } from '@/hooks/useWorkspace'
import { campaignsApi } from '@/api/campaigns'
import { draftsApi } from '@/api/drafts'
import { calendarApi } from '@/api/calendar'
import { useCampaignMetrics } from '@/hooks/useAnalytics'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Dialog, DialogContent, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { formatDate, formatNumber, getInitials, platformColor, cn } from '@/lib/utils'
import { CampaignForm } from './CampaignForm'
import type { MessagingSnippet, UpdateCampaignInput } from '@/types'
import type { CampaignMetrics, MemberContribution } from '@/types/analytics'

// ── Helpers (shared with CampaignForm) ──

function getSnippetType(text: string): 'exact' | 'theme' {
  const t = text.trim()
  return t.startsWith('"') && t.endsWith('"') ? 'exact' : 'theme'
}

function extractVariables(text: string): string[] {
  const matches = text.match(/\{\{([^}]+)\}\}/g) || []
  return matches.map((m) => m.replace(/\{\{|\}\}/g, '').trim())
}

const PURPOSE_LABELS: Record<string, string> = {
  awareness: 'Awareness',
  engagement: 'Engagement',
  conversion: 'Conversion',
  nurture: 'Nurture',
}

const PURPOSE_COLORS: Record<string, string> = {
  awareness: 'bg-blue-100 text-blue-800',
  engagement: 'bg-green-100 text-green-800',
  conversion: 'bg-orange-100 text-orange-800',
  nurture: 'bg-purple-100 text-purple-800',
}

const LENGTH_LABELS: Record<string, string> = {
  evergreen: 'Evergreen',
  custom: 'Custom',
  end_of_week: 'End of Week',
  end_of_month: 'End of Month',
  end_of_quarter: 'End of Quarter',
  end_of_year: 'End of Year',
  days: 'Fixed Days',
}

// ── Snippet Card ──

function SnippetCard({ snippet }: { snippet: MessagingSnippet }) {
  const type = getSnippetType(snippet.text)
  const variables = extractVariables(snippet.text)
  return (
    <div className="rounded border p-3 space-y-1">
      <Badge variant={type === 'exact' ? 'default' : 'secondary'} className="text-xs">
        {type === 'exact' ? 'Exact Language' : 'Theme'}
      </Badge>
      <p className="text-sm whitespace-pre-wrap">{snippet.text}</p>
      {variables.length > 0 && (
        <p className="text-xs text-muted-foreground">
          Variables:{' '}
          {variables.map((v) => (
            <code key={v} className="bg-muted px-1 rounded mx-0.5">{`{{${v}}}`}</code>
          ))}
        </p>
      )}
    </div>
  )
}

// ── Performance Tab ──

function PerformanceMetricCard({ title, value, icon: Icon, color }: {
  title: string
  value: string | number
  icon: React.ElementType
  color: string
}) {
  return (
    <div className="flex items-center gap-3 rounded-lg border p-4">
      <div className={cn('flex h-10 w-10 items-center justify-center rounded-lg', color)}>
        <Icon className="h-5 w-5" />
      </div>
      <div>
        <p className="text-sm text-muted-foreground">{title}</p>
        <p className="text-xl font-bold">{typeof value === 'number' ? formatNumber(value) : value}</p>
      </div>
    </div>
  )
}

function PerformanceTab({ campaignId }: { campaignId: string }) {
  const { data: metrics, isLoading } = useCampaignMetrics(campaignId)

  if (isLoading) return <LoadingSpinner />

  if (!metrics) {
    return (
      <Card>
        <CardContent className="p-8 text-center text-muted-foreground">
          No performance data available yet. Data will appear once posts are published.
        </CardContent>
      </Card>
    )
  }

  return (
    <div className="space-y-6">
      {/* Summary bar */}
      <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-5">
        <PerformanceMetricCard
          title="Total Posts"
          value={metrics.total_posts}
          icon={BarChart3}
          color="bg-blue-100 text-blue-600"
        />
        <PerformanceMetricCard
          title="Total Impressions"
          value={metrics.total_impressions}
          icon={Eye}
          color="bg-indigo-100 text-indigo-600"
        />
        <PerformanceMetricCard
          title="EMV"
          value={`$${formatNumber(Math.round(metrics.emv_usd))}`}
          icon={DollarSign}
          color="bg-emerald-100 text-emerald-600"
        />
        <PerformanceMetricCard
          title="Engagement Rate"
          value={`${metrics.engagement_rate.toFixed(2)}%`}
          icon={Heart}
          color="bg-pink-100 text-pink-600"
        />
        <PerformanceMetricCard
          title="Participants"
          value={metrics.participating_members}
          icon={Users}
          color="bg-purple-100 text-purple-600"
        />
      </div>

      {/* Daily impressions chart */}
      {metrics.daily_impressions && metrics.daily_impressions.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">Daily Impressions</CardTitle>
          </CardHeader>
          <CardContent>
            <ResponsiveContainer width="100%" height={300}>
              <AreaChart data={metrics.daily_impressions}>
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
                  formatter={(value: number) => [formatNumber(value), 'Impressions']}
                />
                <Area type="monotone" dataKey="impressions" stroke="#6366f1" fill="#6366f180" />
              </AreaChart>
            </ResponsiveContainer>
          </CardContent>
        </Card>
      )}

      {/* Member contribution table */}
      {metrics.by_member && metrics.by_member.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">Member Contributions</CardTitle>
          </CardHeader>
          <CardContent>
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b text-left">
                    <th className="pb-2 font-medium text-muted-foreground">Member</th>
                    <th className="pb-2 font-medium text-muted-foreground text-right">Posts</th>
                    <th className="pb-2 font-medium text-muted-foreground text-right">Impressions</th>
                    <th className="pb-2 font-medium text-muted-foreground text-right">Engagement</th>
                    <th className="pb-2 font-medium text-muted-foreground text-right">EMV</th>
                    <th className="pb-2 font-medium text-muted-foreground text-right">% of Total</th>
                  </tr>
                </thead>
                <tbody>
                  {[...metrics.by_member]
                    .sort((a, b) => b.impressions - a.impressions)
                    .map((member) => (
                      <tr key={member.user_id} className="border-b last:border-0">
                        <td className="py-3">
                          <div className="flex items-center gap-2">
                            <Avatar className="h-7 w-7">
                              <AvatarImage src={member.photo_url || undefined} />
                              <AvatarFallback className="text-xs">
                                {getInitials(member.display_name)}
                              </AvatarFallback>
                            </Avatar>
                            <span className="font-medium">{member.display_name || 'Unknown'}</span>
                          </div>
                        </td>
                        <td className="py-3 text-right">{member.posts_count}</td>
                        <td className="py-3 text-right">{formatNumber(member.impressions)}</td>
                        <td className="py-3 text-right">{formatNumber(member.engagement)}</td>
                        <td className="py-3 text-right text-emerald-600">
                          ${formatNumber(Math.round(member.emv_usd))}
                        </td>
                        <td className="py-3 text-right text-muted-foreground">
                          {member.pct_of_total.toFixed(1)}%
                        </td>
                      </tr>
                    ))}
                </tbody>
              </table>
            </div>
          </CardContent>
        </Card>
      )}
    </div>
  )
}

// ── Page ──

export default function CampaignDetailPage() {
  const { campaignId } = useParams<{ campaignId: string }>()
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [editOpen, setEditOpen] = useState(false)
  const [activeTab, setActiveTab] = useState('details')

  const campaignQuery = useQuery({
    queryKey: ['campaign', workspaceId, campaignId],
    queryFn: () => campaignsApi.get(workspaceId, campaignId!),
    enabled: !!workspaceId && !!campaignId,
  })

  const draftsQuery = useQuery({
    queryKey: ['drafts', workspaceId, { campaign_id: campaignId }],
    queryFn: () => draftsApi.list(workspaceId, { campaign_id: campaignId }),
    enabled: !!workspaceId && !!campaignId,
  })

  const eventsQuery = useQuery({
    queryKey: ['calendar_events', workspaceId, { campaign_id: campaignId }],
    queryFn: () => calendarApi.list(workspaceId, { campaign_id: campaignId }),
    enabled: !!workspaceId && !!campaignId,
  })

  const removeAssignmentMutation = useMutation({
    mutationFn: (assignmentId: string) =>
      campaignsApi.deleteAssignment(workspaceId, campaignId!, assignmentId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['campaign', workspaceId, campaignId] })
      toast.success('User removed from campaign')
    },
  })

  const updateMutation = useMutation({
    mutationFn: (data: UpdateCampaignInput) =>
      campaignsApi.update(workspaceId, campaignId!, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['campaign', workspaceId, campaignId] })
      toast.success('Campaign updated')
      setEditOpen(false)
    },
    onError: () => toast.error('Failed to update campaign'),
  })

  const campaign = campaignQuery.data
  const drafts = draftsQuery.data?.drafts || []
  const events = eventsQuery.data?.events || []

  if (campaignQuery.isLoading) return <LoadingSpinner />
  if (!campaign) return <div className="text-center py-8">Campaign not found</div>

  return (
    <div>
      <div className="mb-4">
        <Link
          to={'/campaigns'}
          className="text-sm text-muted-foreground hover:text-foreground flex items-center gap-1"
        >
          <ArrowLeft className="h-4 w-4" /> Back to Campaigns
        </Link>
      </div>

      <PageHeader
        title={campaign.title}
        description={campaign.description || undefined}
        action={
          <div className="flex items-center gap-2">
            <StatusBadge status={campaign.status} />
            <Button variant="outline" size="sm" onClick={() => setEditOpen(true)}>
              <Pencil className="h-4 w-4 mr-2" />
              Edit
            </Button>
          </div>
        }
      />

      {/* Tabs: Details | Performance */}
      <Tabs value={activeTab} onValueChange={setActiveTab} className="mt-6">
        <TabsList>
          <TabsTrigger value="details">Details</TabsTrigger>
          <TabsTrigger value="performance">
            <BarChart3 className="h-4 w-4 mr-1" />
            Performance
          </TabsTrigger>
        </TabsList>

        <TabsContent value="performance" className="mt-6">
          <PerformanceTab campaignId={campaignId!} />
        </TabsContent>

        <TabsContent value="details" className="mt-6">
          <div className="grid gap-6 lg:grid-cols-3">
            {/* Main column */}
            <div className="lg:col-span-2 space-y-6">

              {/* Details */}
              <Card>
                <CardHeader><CardTitle className="text-lg">Details</CardTitle></CardHeader>
                <CardContent className="space-y-4">
                  <div className="grid grid-cols-2 gap-4 text-sm">
                    <div>
                      <p className="text-muted-foreground">Purpose</p>
                      {campaign.purpose ? (
                        <span className={`inline-flex items-center rounded-full px-2 py-0.5 text-xs font-medium mt-1 ${PURPOSE_COLORS[campaign.purpose] ?? ''}`}>
                          {PURPOSE_LABELS[campaign.purpose] ?? campaign.purpose}
                        </span>
                      ) : (
                        <p className="font-medium">--</p>
                      )}
                    </div>
                    <div>
                      <p className="text-muted-foreground">Campaign Length</p>
                      <p className="font-medium">{LENGTH_LABELS[campaign.campaign_length_type] ?? campaign.campaign_length_type}</p>
                    </div>
                    <div>
                      <p className="text-muted-foreground">Start Date</p>
                      <p className="font-medium">{formatDate(campaign.start_date)}</p>
                    </div>
                    <div>
                      <p className="text-muted-foreground">End Date</p>
                      <p className="font-medium">{formatDate(campaign.end_date)}</p>
                    </div>
                  </div>

                  {(campaign.platforms?.length ?? 0) > 0 && (
                    <div>
                      <p className="text-sm text-muted-foreground mb-1">Platforms</p>
                      <div className="flex flex-wrap gap-1">
                        {campaign.platforms!.map((p) => (
                          <Badge key={p} variant="outline">{p}</Badge>
                        ))}
                      </div>
                    </div>
                  )}

                  {(campaign.tags?.length ?? 0) > 0 && (
                    <div>
                      <p className="text-sm text-muted-foreground mb-1">Tags</p>
                      <div className="flex flex-wrap gap-1">
                        {campaign.tags!.map((tag) => (
                          <Badge key={tag} variant="secondary">{tag}</Badge>
                        ))}
                      </div>
                    </div>
                  )}
                </CardContent>
              </Card>

              {/* Messaging Snippets */}
              <Card>
                <CardHeader><CardTitle className="text-lg">Messaging Snippets</CardTitle></CardHeader>
                <CardContent className="space-y-3">
                  {(campaign.messaging_snippets?.length ?? 0) === 0 ? (
                    <p className="text-sm text-muted-foreground">No snippets defined</p>
                  ) : (
                    campaign.messaging_snippets!.map((snippet, i) => (
                      <SnippetCard key={i} snippet={snippet} />
                    ))
                  )}
                </CardContent>
              </Card>

              {/* Target ICPs & Industries */}
              {((campaign.icps?.length ?? 0) > 0 || (campaign.industries?.length ?? 0) > 0) && (
                <Card>
                  <CardHeader><CardTitle className="text-lg">Targeting</CardTitle></CardHeader>
                  <CardContent className="space-y-3">
                    {(campaign.icps?.length ?? 0) > 0 && (
                      <div>
                        <p className="text-sm text-muted-foreground mb-1">ICPs</p>
                        <div className="flex flex-wrap gap-1">
                          {campaign.icps!.map((icp) => (
                            <Badge key={icp.id} variant="outline">{icp.name}</Badge>
                          ))}
                        </div>
                      </div>
                    )}
                    {(campaign.industries?.length ?? 0) > 0 && (
                      <div>
                        <p className="text-sm text-muted-foreground mb-1">Industries</p>
                        <div className="flex flex-wrap gap-1">
                          {campaign.industries!.map((ind) => (
                            <Badge key={ind.id} variant="outline">{ind.name}</Badge>
                          ))}
                        </div>
                      </div>
                    )}
                  </CardContent>
                </Card>
              )}

              {/* Drafts */}
              <Card>
                <CardHeader className="flex flex-row items-center justify-between">
                  <CardTitle className="text-lg">Drafts</CardTitle>
                  <Button variant="outline" size="sm" asChild>
                    <Link to={'/compose'}>New Draft</Link>
                  </Button>
                </CardHeader>
                <CardContent>
                  {drafts.length === 0 ? (
                    <p className="text-sm text-muted-foreground text-center py-4">No drafts yet</p>
                  ) : (
                    <div className="space-y-2">
                      {drafts.slice(0, 10).map((draft) => (
                        <div key={draft.id} className="flex items-center justify-between rounded border p-3">
                          <div className="min-w-0">
                            <p className="text-sm line-clamp-1">{draft.content}</p>
                            <p className="text-xs text-muted-foreground">{formatDate(draft.scheduled_for)}</p>
                          </div>
                          <Badge variant="secondary" className={platformColor(draft.platform)}>
                            {draft.platform}
                          </Badge>
                        </div>
                      ))}
                    </div>
                  )}
                </CardContent>
              </Card>

              {/* Calendar Events */}
              <Card>
                <CardHeader><CardTitle className="text-lg">Calendar Events</CardTitle></CardHeader>
                <CardContent>
                  {events.length === 0 ? (
                    <p className="text-sm text-muted-foreground text-center py-4">No events</p>
                  ) : (
                    <div className="space-y-2">
                      {events.slice(0, 10).map((event) => (
                        <div key={event.id} className="flex items-center justify-between rounded border p-3">
                          <div>
                            <p className="text-sm font-medium">{event.title}</p>
                            <p className="text-xs text-muted-foreground">
                              {formatDate(event.scheduled_for, 'MMM d, yyyy h:mm a')}
                            </p>
                          </div>
                          <StatusBadge status={event.status} />
                        </div>
                      ))}
                    </div>
                  )}
                </CardContent>
              </Card>
            </div>

            {/* Sidebar */}
            <div className="space-y-6">

              {/* Teams */}
              <Card>
                <CardHeader><CardTitle className="text-lg">Teams</CardTitle></CardHeader>
                <CardContent>
                  {(campaign.teams?.length ?? 0) === 0 ? (
                    <p className="text-sm text-muted-foreground">No teams</p>
                  ) : (
                    <div className="flex flex-wrap gap-2">
                      {campaign.teams!.map((team) => (
                        <Badge key={team.id} variant="outline">{team.name}</Badge>
                      ))}
                    </div>
                  )}
                </CardContent>
              </Card>

              {/* Products */}
              <Card>
                <CardHeader><CardTitle className="text-lg">Products</CardTitle></CardHeader>
                <CardContent>
                  {(campaign.products?.length ?? 0) === 0 ? (
                    <p className="text-sm text-muted-foreground">No products</p>
                  ) : (
                    <div className="space-y-2">
                      {campaign.products!.map((product) => (
                        <div key={product.id} className="rounded border p-2">
                          <p className="text-sm font-medium">{product.name}</p>
                          {product.description && (
                            <p className="text-xs text-muted-foreground">{product.description}</p>
                          )}
                        </div>
                      ))}
                    </div>
                  )}
                </CardContent>
              </Card>

              {/* Assigned Users */}
              <Card>
                <CardHeader className="flex flex-row items-center justify-between">
                  <CardTitle className="text-lg">Assigned Users</CardTitle>
                  <Button variant="ghost" size="icon">
                    <UserPlus className="h-4 w-4" />
                  </Button>
                </CardHeader>
                <CardContent>
                  {(campaign.assigned_users?.length ?? 0) === 0 ? (
                    <p className="text-sm text-muted-foreground text-center py-4">No users assigned</p>
                  ) : (
                    <div className="space-y-3">
                      {campaign.assigned_users!.map((user) => (
                        <div key={user.id} className="flex items-center justify-between">
                          <div className="flex items-center gap-3">
                            <Avatar className="h-8 w-8">
                              <AvatarImage src={user.photo_url || undefined} />
                              <AvatarFallback className="text-xs">
                                {getInitials(user.display_name || user.email)}
                              </AvatarFallback>
                            </Avatar>
                            <div>
                              <p className="text-sm font-medium">{user.display_name || user.email}</p>
                              <p className="text-xs text-muted-foreground">{user.email}</p>
                            </div>
                          </div>
                          <Button
                            variant="ghost"
                            size="icon"
                            className="h-8 w-8 text-muted-foreground hover:text-destructive"
                            onClick={() => removeAssignmentMutation.mutate(user.id)}
                          >
                            <Trash2 className="h-3 w-3" />
                          </Button>
                        </div>
                      ))}
                    </div>
                  )}
                </CardContent>
              </Card>
            </div>
          </div>
        </TabsContent>
      </Tabs>

      {/* Edit Dialog */}
      <Dialog open={editOpen} onOpenChange={setEditOpen}>
        <DialogContent className="max-w-2xl max-h-[85vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Edit Campaign</DialogTitle>
          </DialogHeader>
          <CampaignForm
            initial={campaign}
            workspaceId={workspaceId}
            loading={updateMutation.isPending}
            onCancel={() => setEditOpen(false)}
            onSubmit={(data) => updateMutation.mutate(data)}
          />
        </DialogContent>
      </Dialog>
    </div>
  )
}
