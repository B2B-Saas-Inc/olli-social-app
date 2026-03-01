import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import {
  Crown, CreditCard, Activity, Users, ExternalLink, RefreshCw,
  TrendingUp, Mail, CheckCircle2
} from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { billingApi } from '@/api/billing'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { formatDate, formatCurrency } from '@/lib/utils'
import { StatusBadge } from '@/components/shared/StatusBadge'
import type { SubscriptionPlan } from '@/types'

const FEATURE_LABELS: Record<string, string> = {
  basic_campaigns: 'Campaigns',
  basic_drafts: 'Drafts',
  basic_calendar: 'Calendar',
  asset_library: 'Library',
  advanced_campaigns: 'Advanced Campaigns',
  team_management: 'Team Management',
  analytics: 'Analytics',
  integrations: 'Integrations',
  amplification: 'Amplify',
  leaderboard: 'Leaderboard',
  ai_content_generation: 'AI Content',
  prospecting_basic: 'Prospecting',
  prospecting_advanced: 'Advanced Prospecting',
  custom_domain: 'Custom Domain',
  priority_support: 'Priority Support',
  api_access: 'API Access',
  sso: 'SSO',
  advanced_ai: 'Advanced AI',
  white_label: 'White Label',
  compose: 'Compose',
  social_inbox: 'Social Inbox',
  incentives: 'Incentives',
  influencers: 'Influencers',
}

function planPrice(plan: SubscriptionPlan): string {
  if (plan.free) return 'Free'
  if (plan.slug === 'custom') return 'Custom pricing'
  return `$${plan.price_per_user_dollars}/month`
}

function planSubtitle(plan: SubscriptionPlan): string {
  if (plan.free) return 'Up to 3 team members'
  if (plan.slug === 'team') return 'Includes 3 users · +$29/user up to 10'
  if (plan.slug === 'custom') return 'Unlimited team members'
  return ''
}

function healthScore(requestsUsed: number, requestsLimit: number): number {
  if (!requestsLimit) return 100
  const usage = requestsUsed / requestsLimit
  return Math.max(0, Math.round((1 - usage) * 100))
}

export default function BillingPage() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [activeTab, setActiveTab] = useState('overview')

  const billingQuery = useQuery({
    queryKey: ['billing', workspaceId],
    queryFn: () => billingApi.getBillingInfo(workspaceId),
    enabled: !!workspaceId,
    refetchInterval: false,
  })

  const invoicesQuery = useQuery({
    queryKey: ['invoices', workspaceId],
    queryFn: () => billingApi.listInvoices(workspaceId),
    enabled: !!workspaceId && activeTab === 'history',
  })

  const checkoutMutation = useMutation({
    mutationFn: (priceId: string) => billingApi.checkout(workspaceId, priceId),
    onSuccess: (data) => {
      if (data.url) window.location.href = data.url
    },
    onError: () => toast.error('Failed to start checkout. Please try again.'),
  })

  const portalMutation = useMutation({
    mutationFn: () => billingApi.portal(workspaceId),
    onSuccess: (data) => {
      if (data.url) window.open(data.url, '_blank')
    },
    onError: () => toast.error('Failed to open billing portal.'),
  })

  const billing = billingQuery.data
  const invoices = invoicesQuery.data?.invoices || []
  const usage = billing?.usage
  const plans = billing?.plans || []
  const teamUsage = billing?.team_usage || []

  const currentPlanSlug = billing?.current_plan?.slug || 'free'
  const isCustom = currentPlanSlug === 'custom'
  const healthPct = healthScore(usage?.ai_requests_used || 0, usage?.ai_requests_limit || 0)

  if (billingQuery.isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-6 p-6">
      {/* Header */}
      <div className="flex items-start justify-between">
        <div>
          <h1 className="text-2xl font-bold">Billing & Subscription</h1>
          <p className="text-sm text-muted-foreground mt-1">
            Manage your subscription and view usage details
          </p>
        </div>
        <div className="flex gap-2">
          <Button
            variant="outline"
            onClick={() => {
              queryClient.invalidateQueries({ queryKey: ['billing', workspaceId] })
              queryClient.invalidateQueries({ queryKey: ['invoices', workspaceId] })
            }}
          >
            <RefreshCw className="mr-2 h-4 w-4" />
            Refresh Data
          </Button>
          <Button
            variant="outline"
            onClick={() => portalMutation.mutate()}
            disabled={portalMutation.isPending}
          >
            <CreditCard className="mr-2 h-4 w-4" />
            Stripe Portal
            <ExternalLink className="ml-2 h-3 w-3" />
          </Button>
        </div>
      </div>

      <Tabs value={activeTab} onValueChange={setActiveTab}>
        <TabsList className="grid w-full grid-cols-4">
          <TabsTrigger value="overview">Overview</TabsTrigger>
          <TabsTrigger value="usage">Usage & Limits</TabsTrigger>
          <TabsTrigger value="history">Billing History</TabsTrigger>
          <TabsTrigger value="team">Team Usage</TabsTrigger>
        </TabsList>

        {/* ── Overview Tab ── */}
        <TabsContent value="overview" className="space-y-4 mt-4">
          <div className="grid gap-4 md:grid-cols-2">
            {/* Current Plan */}
            <Card>
              <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
                <CardTitle className="flex items-center gap-2">
                  <Crown className="h-5 w-5" />
                  Current Plan
                </CardTitle>
                <Badge variant="secondary" className="capitalize">
                  {billing?.current_plan?.name || 'Free'}
                </Badge>
              </CardHeader>
              <CardContent className="space-y-4">
                <div>
                  <p className="text-3xl font-bold">
                    {billing?.current_plan ? planPrice(billing.current_plan) : 'Free'}
                  </p>
                  <p className="text-sm text-muted-foreground mt-1">
                    {billing?.current_plan ? planSubtitle(billing.current_plan) : 'Up to 3 team members'}
                  </p>
                </div>

                <div className="border-t pt-4">
                  <p className="text-sm font-medium mb-3">Plan Features</p>
                  <div className="grid grid-cols-2 gap-1.5">
                    {(billing?.current_plan?.features || ['basic_campaigns', 'basic_drafts', 'basic_calendar', 'asset_library']).map((f) => (
                      <div key={f} className="flex items-center gap-1.5 text-sm text-muted-foreground">
                        <CheckCircle2 className="h-3.5 w-3.5 text-primary shrink-0" />
                        {FEATURE_LABELS[f] || f}
                      </div>
                    ))}
                  </div>
                </div>

                {/* Upgrade / Subscribe options */}
                {!isCustom && (
                  <div className="border-t pt-4 space-y-2">
                    {plans.filter(p => !p.free && p.slug !== 'custom').map(plan => {
                      const isCurrent = plan.slug === currentPlanSlug
                      const hasStripeSubscription = !!billing?.stripe_customer_id && !!billing?.current_period_end
                      if (isCurrent && hasStripeSubscription) return null

                      return (
                        <Button
                          key={plan.id}
                          className="w-full"
                          onClick={() => plan.stripe_price_id && checkoutMutation.mutate(plan.stripe_price_id)}
                          disabled={checkoutMutation.isPending || !plan.stripe_price_id}
                        >
                          {isCurrent
                            ? `Subscribe to ${plan.name} – ${planPrice(plan)}`
                            : `Upgrade to ${plan.name} – ${planPrice(plan)}`}
                        </Button>
                      )
                    })}
                    <Button
                      variant="outline"
                      className="w-full"
                      onClick={() => { window.location.href = 'mailto:sales@olli.social' }}
                    >
                      Contact Sales for Custom Plan
                    </Button>
                  </div>
                )}
              </CardContent>
            </Card>

            {/* Workspace Subscription */}
            <Card>
              <CardHeader>
                <CardTitle className="flex items-center gap-2">
                  <CreditCard className="h-5 w-5" />
                  Workspace Subscription
                </CardTitle>
              </CardHeader>
              <CardContent className="space-y-4">
                <div className="space-y-3">
                  <div className="flex items-center justify-between">
                    <span className="text-sm text-muted-foreground">Status</span>
                    <StatusBadge status={billing?.subscription_status || 'active'} />
                  </div>
                  <div className="flex items-center justify-between">
                    <span className="text-sm text-muted-foreground">Next Billing</span>
                    <span className="text-sm font-medium">
                      {billing?.current_period_end
                        ? formatDate(billing.current_period_end)
                        : '—'}
                    </span>
                  </div>
                  <div className="flex items-center justify-between">
                    <span className="text-sm text-muted-foreground">Customer ID</span>
                    <span className="text-sm font-mono text-muted-foreground">
                      {billing?.stripe_customer_id ? '···' : '—'}
                    </span>
                  </div>
                  <div className="flex items-center justify-between">
                    <span className="text-sm text-muted-foreground">Plan Type</span>
                    <span className="text-sm font-medium capitalize">
                      {billing?.current_plan?.name || 'Free'}
                    </span>
                  </div>
                </div>

                {isCustom || currentPlanSlug === 'team' ? (
                  <div className="border-t pt-4 text-center space-y-2">
                    <p className="text-sm text-muted-foreground">Need to add more than 10 teammates?</p>
                    <Button variant="outline" size="sm" asChild>
                      <a href="mailto:sales@olli.social">
                        <Mail className="mr-2 h-4 w-4" />
                        Contact Sales
                      </a>
                    </Button>
                  </div>
                ) : null}
              </CardContent>
            </Card>
          </div>
        </TabsContent>

        {/* ── Usage & Limits Tab ── */}
        <TabsContent value="usage" className="space-y-4 mt-4">
          <div className="grid gap-4 md:grid-cols-2">
            {/* Usage This Month */}
            <Card>
              <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
                <CardTitle className="flex items-center gap-2">
                  <TrendingUp className="h-5 w-5" />
                  Usage This Month
                </CardTitle>
                <span className="flex items-center gap-1.5 text-xs text-green-500">
                  <Activity className="h-3 w-3" />
                  Real-time
                </span>
              </CardHeader>
              <CardContent className="space-y-4">
                <div className="space-y-3">
                  <UsageRow
                    label="AI Generations"
                    used={usage?.ai_requests_used || 0}
                    limit={usage?.ai_requests_limit || 0}
                  />
                  <UsageRow
                    label="Team Members"
                    used={usage?.members_used || 0}
                    limit={usage?.members_limit || 0}
                    showBar
                  />
                  <UsageRow
                    label="Integrations"
                    used={usage?.integrations_used || 0}
                    limit={usage?.integrations_limit || 0}
                  />
                </div>
              </CardContent>
            </Card>

            {/* Usage Analytics */}
            <Card>
              <CardHeader>
                <CardTitle className="flex items-center gap-2">
                  <Activity className="h-5 w-5" />
                  Usage Analytics
                </CardTitle>
              </CardHeader>
              <CardContent>
                <div className="grid grid-cols-1 gap-6 text-center">
                  <div>
                    <p className="text-3xl font-bold">{usage?.ai_requests_used ?? 0}</p>
                    <p className="text-sm text-muted-foreground mt-1">Total Requests</p>
                  </div>
                  <div>
                    <p className="text-3xl font-bold">{(usage?.total_tokens ?? 0).toLocaleString()}</p>
                    <p className="text-sm text-muted-foreground mt-1">Total Tokens</p>
                  </div>
                  <div>
                    <p className="text-3xl font-bold">{healthPct}%</p>
                    <p className="text-sm text-muted-foreground mt-1">Health Score</p>
                  </div>
                </div>
              </CardContent>
            </Card>
          </div>

          {/* Plan Limits Comparison */}
          <Card>
            <CardHeader>
              <CardTitle>Plan Limits Comparison</CardTitle>
              <p className="text-sm text-muted-foreground">Compare limits across different plans</p>
            </CardHeader>
            <CardContent>
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead className="font-semibold">Feature</TableHead>
                    {plans.map(plan => (
                      <TableHead key={plan.id} className="font-semibold">
                        {plan.name}
                        {plan.slug === currentPlanSlug && (
                          <Badge variant="secondary" className="ml-2 text-xs">Current</Badge>
                        )}
                      </TableHead>
                    ))}
                  </TableRow>
                </TableHeader>
                <TableBody>
                  <LimitRow label="AI Requests/Month" field="ai_generations" plans={plans} />
                  <LimitRow label="Team Members" field="members" plans={plans} />
                  <LimitRow label="Campaigns" field="campaigns" plans={plans} />
                  <LimitRow label="Drafts/Month" field="drafts" plans={plans} />
                  <LimitRow label="Assets" field="assets" plans={plans} />
                  <LimitRow label="Integrations" field="integrations" plans={plans} />
                </TableBody>
              </Table>
            </CardContent>
          </Card>
        </TabsContent>

        {/* ── Billing History Tab ── */}
        <TabsContent value="history" className="mt-4">
          <Card>
            <CardHeader>
              <CardTitle className="flex items-center gap-2">
                <CreditCard className="h-5 w-5" />
                Billing History
              </CardTitle>
              <p className="text-sm text-muted-foreground">View and download your invoices</p>
            </CardHeader>
            <CardContent>
              {invoicesQuery.isLoading ? (
                <div className="py-8 flex justify-center"><LoadingSpinner /></div>
              ) : invoices.length === 0 ? (
                <p className="text-sm text-muted-foreground text-center py-12">
                  No invoices found. Your first invoice will appear here after your first billing period.
                </p>
              ) : (
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Date</TableHead>
                      <TableHead>Period</TableHead>
                      <TableHead>Amount</TableHead>
                      <TableHead>Status</TableHead>
                      <TableHead></TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {invoices.map((invoice) => (
                      <TableRow key={invoice.id}>
                        <TableCell>{formatDate(invoice.paid_at || invoice.created_at)}</TableCell>
                        <TableCell>
                          {formatDate(invoice.period_start)} – {formatDate(invoice.period_end)}
                        </TableCell>
                        <TableCell className="font-medium">
                          {formatCurrency(invoice.amount_cents)}
                        </TableCell>
                        <TableCell><StatusBadge status={invoice.status} /></TableCell>
                        <TableCell>
                          {invoice.invoice_url && (
                            <a
                              href={invoice.invoice_url}
                              target="_blank"
                              rel="noopener noreferrer"
                              className="text-primary hover:underline text-sm"
                            >
                              View
                            </a>
                          )}
                        </TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              )}
            </CardContent>
          </Card>
        </TabsContent>

        {/* ── Team Usage Tab ── */}
        <TabsContent value="team" className="space-y-4 mt-4">
          <Card>
            <CardHeader>
              <CardTitle className="flex items-center gap-2">
                <Users className="h-5 w-5" />
                Team Usage Breakdown
              </CardTitle>
              <p className="text-sm text-muted-foreground">Individual usage statistics for your team members</p>
            </CardHeader>
            <CardContent>
              {teamUsage.length === 0 ? (
                <p className="text-sm text-muted-foreground text-center py-12">
                  No team usage data available. Team usage will appear here once team members start using AI features.
                </p>
              ) : (
                <Table>
                  <TableHeader>
                    <TableRow>
                      <TableHead>Member</TableHead>
                      <TableHead>Role</TableHead>
                      <TableHead className="text-right">Requests</TableHead>
                      <TableHead className="text-right">Tokens</TableHead>
                    </TableRow>
                  </TableHeader>
                  <TableBody>
                    {teamUsage.map((member) => (
                      <TableRow key={member.user_id}>
                        <TableCell>
                          <div>
                            <p className="font-medium">{member.display_name || '—'}</p>
                            <p className="text-xs text-muted-foreground">{member.email}</p>
                          </div>
                        </TableCell>
                        <TableCell className="capitalize">{member.role}</TableCell>
                        <TableCell className="text-right">{member.request_count}</TableCell>
                        <TableCell className="text-right">{member.total_tokens.toLocaleString()}</TableCell>
                      </TableRow>
                    ))}
                  </TableBody>
                </Table>
              )}
            </CardContent>
          </Card>

          {/* Team Summary */}
          <Card>
            <CardHeader>
              <CardTitle>Team Usage Summary</CardTitle>
            </CardHeader>
            <CardContent>
              <div className="grid grid-cols-3 gap-6 text-center">
                <div>
                  <p className="text-3xl font-bold">{teamUsage.length}</p>
                  <p className="text-sm text-muted-foreground mt-1">Total Users</p>
                </div>
                <div>
                  <p className="text-3xl font-bold">
                    {teamUsage.reduce((sum, m) => sum + m.request_count, 0)}
                  </p>
                  <p className="text-sm text-muted-foreground mt-1">Total Requests</p>
                </div>
                <div>
                  <p className="text-3xl font-bold">
                    {teamUsage.reduce((sum, m) => sum + m.total_tokens, 0).toLocaleString()}
                  </p>
                  <p className="text-sm text-muted-foreground mt-1">Total Tokens</p>
                </div>
              </div>
            </CardContent>
          </Card>
        </TabsContent>
      </Tabs>
    </div>
  )
}

function UsageRow({
  label,
  used,
  limit,
  showBar = false,
}: {
  label: string
  used: number
  limit: number
  showBar?: boolean
}) {
  const pct = limit > 0 ? Math.min(100, (used / limit) * 100) : 0

  return (
    <div className="space-y-1">
      <div className="flex items-center justify-between text-sm">
        <span className="text-muted-foreground">{label}</span>
        <span className="font-medium tabular-nums">
          {used.toLocaleString()} / {limit >= 999 ? '∞' : limit.toLocaleString()}
        </span>
      </div>
      {showBar && limit < 999 && (
        <div className="h-2 bg-muted rounded-full overflow-hidden">
          <div
            className="h-2 bg-primary rounded-full transition-all"
            style={{ width: `${pct}%` }}
          />
        </div>
      )}
    </div>
  )
}

function LimitRow({
  label,
  field,
  plans,
}: {
  label: string
  field: string
  plans: SubscriptionPlan[]
}) {
  function displayLimit(plan: SubscriptionPlan, field: string): string {
    if (plan.slug === 'custom') return '∞'
    const val = plan.limits[field]
    if (val === undefined) return '—'
    if (val >= 999) return '∞'
    return val.toLocaleString()
  }

  return (
    <TableRow>
      <TableCell className="font-medium">{label}</TableCell>
      {plans.map(plan => (
        <TableCell key={plan.id}>{displayLimit(plan, field)}</TableCell>
      ))}
    </TableRow>
  )
}
