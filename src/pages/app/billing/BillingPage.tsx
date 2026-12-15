import { useState, useEffect, useCallback } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import {
  Crown, CreditCard, Activity, Users, ExternalLink, RefreshCw,
  TrendingUp, Mail, CheckCircle2, Send
} from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import { useIsSubscriptionBlocked } from '@/hooks/useSubscriptionBlock'
import { isSubscriptionCurrent, needsNewSubscription, needsPaymentUpdate } from '@/utils/subscription'
import { billingApi } from '@/api/billing'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { formatDate, formatCurrency } from '@/lib/utils'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { BillingErrorBoundary } from '@/components/billing/BillingErrorBoundary'
import { apiClient } from '@/api/client'
import type { SubscriptionPlan } from '@/types'
import { hasYearlyPrice, planPrice, planSubtitle, priceIdFor, type BillingInterval } from '@/utils/planPricing'
import { defaultInterval, recalledBillingChoice } from '@/utils/billingChoice'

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
  x_publishing: 'Posting to X',
  branded_short_links: 'Your own short-link domain',
  remove_olli_signoff: 'No “Posted via Olli Social” line',
  bio_scheduling: 'Scheduled Link in bio links',
  social_inbox: 'Social Inbox',
  incentives: 'Incentives',
  influencers: 'Influencers',
}

// A missing, null or negative limit means unlimited.
function isUnlimited(limit: number | null | undefined): limit is null | undefined {
  return limit == null || limit < 0
}

function healthScore(requestsUsed: number, requestsLimit: number | null | undefined): number {
  if (isUnlimited(requestsLimit) || !requestsLimit) return 100
  const usage = requestsUsed / requestsLimit
  return Math.max(0, Math.round((1 - usage) * 100))
}

export default function BillingPage() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [activeTab, setActiveTab] = useState('overview')
  // Null until chosen here, so the default below can follow the billing data.
  const [chosenInterval, setChosenInterval] = useState<BillingInterval | null>(null)

  // --- Task 4: Detect checkout success from URL ---
  const searchParams = new URLSearchParams(window.location.search)
  const checkoutSuccess = searchParams.get('status') === 'success'
  const [showSuccessBanner, setShowSuccessBanner] = useState(checkoutSuccess)

  const billingQuery = useQuery({
    queryKey: ['billing', workspaceId],
    queryFn: () => billingApi.getBillingInfo(workspaceId),
    enabled: !!workspaceId,
    refetchInterval: false,
  })

  // --- Task 4: Poll subscription status after checkout success ---
  useEffect(() => {
    if (!checkoutSuccess || !workspaceId) return

    let pollCount = 0
    const maxPolls = 15 // 15 * 2s = 30s

    const interval = setInterval(async () => {
      pollCount++
      try {
        await queryClient.invalidateQueries({ queryKey: ['billing', workspaceId] })
        const freshData = queryClient.getQueryData<typeof billingQuery.data>(['billing', workspaceId])
        // Stop once Stripe's webhook has landed, or after the last poll. A workspace
        // resubscribing keeps its plan slug, so the status is what changes.
        const isPaidUp = !!freshData?.current_plan && !freshData.current_plan.free && isSubscriptionCurrent(freshData)
        if (isPaidUp || pollCount >= maxPolls) {
          clearInterval(interval)
          // Clean up URL param
          const url = new URL(window.location.href)
          url.searchParams.delete('status')
          window.history.replaceState({}, '', url.toString())
        }
      } catch {
        // Silently continue polling
      }
    }, 2000)

    return () => clearInterval(interval)
  }, [checkoutSuccess, workspaceId, queryClient]) // eslint-disable-line react-hooks/exhaustive-deps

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
    // The API says why, such as a subscription that is still running.
    onError: (error: any) =>
      toast.error(error?.response?.data?.error?.message || 'Failed to start checkout. Please try again.'),
  })

  const portalMutation = useMutation({
    mutationFn: () => billingApi.portal(workspaceId),
    onSuccess: (data) => {
      if (data.url) window.open(data.url, '_blank')
    },
    onError: () => toast.error('Failed to open billing portal.'),
  })

  // --- Task 1: Trial start mutation ---
  const trialMutation = useMutation({
    mutationFn: (priceId: string) => billingApi.startTrial(workspaceId, priceId),
    onSuccess: () => {
      toast.success('Trial started! Enjoy your 14-day free trial.')
      queryClient.invalidateQueries({ queryKey: ['billing', workspaceId] })
    },
    onError: (error: any) => {
      const message = error?.response?.data?.error?.message || error?.message || 'Failed to start trial.'
      toast.error(message)
    },
  })

  // --- Task 5: Contact Sales form state ---
  const [showContactForm, setShowContactForm] = useState(false)
  const [contactForm, setContactForm] = useState({
    name: '',
    company: '',
    email: '',
    user_count: '',
    message: '',
  })
  const [contactSubmitted, setContactSubmitted] = useState(false)

  const contactSalesMutation = useMutation({
    mutationFn: async (data: typeof contactForm) => {
      const response = await apiClient.post('/contact_sales', data)
      return response.data
    },
    onSuccess: () => {
      setContactSubmitted(true)
      setContactForm({ name: '', company: '', email: '', user_count: '', message: '' })
    },
    // The API says which field is wrong, or that the visitor has sent too many.
    onError: (error: any) =>
      toast.error(error?.response?.data?.error?.message || 'Failed to send message. Please try again.'),
  })

  const billing = billingQuery.data
  const invoices = invoicesQuery.data?.invoices || []
  const usage = billing?.usage
  const plans = billing?.plans || []
  const teamUsage = billing?.team_usage || []

  const currentPlanSlug = billing?.current_plan?.slug || 'free'
  const offersYearly = plans.some(hasYearlyPrice)
  const interval: BillingInterval = chosenInterval ?? defaultInterval({
    runningPaidPlan: !!billing?.current_plan && !billing.current_plan.free && isSubscriptionCurrent(billing),
    subscribed: billing?.billing_interval,
    remembered: recalledBillingChoice(),
  })
  const isCustom = currentPlanSlug === 'custom'
  const healthPct = healthScore(usage?.ai_requests_used || 0, usage?.ai_requests_limit)

  // --- Task 1: Determine if trial button should show ---
  // Show trial button for free-plan workspaces that haven't had a trial before
  const isFreePlan = billing?.current_plan?.free || !billing?.current_plan
  const hasHadTrial = !!billing?.trial_ends_at
  const isCurrentlyTrialing = billing?.subscription_status === 'trialing'
  // A lapsed workspace keeps its Stripe customer and period end, so those alone
  // do not mean there is a subscription left to manage. Gated on the API's
  // refusal so a manual override is never sold a subscription it would not use.
  const isBlocked = useIsSubscriptionBlocked()
  const { isAdmin } = useRole()
  const status = billing?.subscription_status
  const canResubscribe = isBlocked && isAdmin && needsNewSubscription(status)
  // Checking out again after a failed payment would leave two subscriptions; the portal fixes this one.
  const awaitsPayment = needsPaymentUpdate(status)
  const showTrialButton = isFreePlan && !hasHadTrial && !isCurrentlyTrialing && !isBlocked && !awaitsPayment

  // Find the first non-free, non-custom plan with a stripe_price_id for the trial
  const trialPlan = plans.find(p => !p.free && p.slug !== 'custom' && p.stripe_price_id)

  if (billingQuery.isLoading) return <LoadingSpinner />

  return (
    <BillingErrorBoundary>
    <div className="space-y-6">
      {/* Task 4: Optimistic checkout success banner */}
      {showSuccessBanner && (
        <div className="rounded-lg bg-status-positive-subtle border border-status-positive-border p-4 mb-6">
          <div className="flex items-center justify-between">
            <p className="text-status-positive-text font-medium">
              {isBlocked
                ? 'Checkout complete. We are waiting for Stripe to confirm your subscription.'
                : 'Your plan has been upgraded! Your new features will be available shortly.'}
            </p>
            <button
              onClick={() => setShowSuccessBanner(false)}
              className="text-status-positive-text hover:text-status-positive-text text-sm"
            >
              Dismiss
            </button>
          </div>
        </div>
      )}

      {/* Header */}
      <div className="flex flex-wrap items-start justify-between gap-3">
        <div>
          <h2 className="text-xl font-semibold">Billing & Subscription</h2>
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

        {/* -- Overview Tab -- */}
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
                    {billing?.current_plan ? planPrice(billing.current_plan, billing.billing_interval) : 'Free'}
                  </p>
                  <p className="text-sm text-muted-foreground mt-1">
                    {billing?.current_plan ? planSubtitle(billing.current_plan, billing.billing_interval) : '1 user'}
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

                {offersYearly && !awaitsPayment && (showTrialButton || !isCustom || canResubscribe) && (
                  <div className="border-t pt-4 space-y-2">
                    <div className="flex gap-2" role="group" aria-label="Billing period">
                      {(['month', 'year'] as const).map(option => (
                        <Button
                          key={option}
                          type="button"
                          size="sm"
                          className="flex-1"
                          variant={interval === option ? 'default' : 'outline'}
                          aria-pressed={interval === option}
                          onClick={() => setChosenInterval(option)}
                        >
                          {option === 'month' ? 'Monthly' : 'Yearly'}
                        </Button>
                      ))}
                    </div>
                    {trialPlan && (
                      <p className="text-xs text-muted-foreground text-center">
                        {planPrice(trialPlan, interval)} · {planSubtitle(trialPlan, interval)}
                      </p>
                    )}
                  </div>
                )}

                {/* Task 1: Trial Button */}
                {showTrialButton && trialPlan && (
                  <div className="border-t pt-4">
                    <Button
                      className="w-full"
                      onClick={() => trialMutation.mutate(priceIdFor(trialPlan, interval))}
                      disabled={trialMutation.isPending}
                    >
                      {trialMutation.isPending ? (
                        <>
                          <RefreshCw className="mr-2 h-4 w-4 animate-spin" />
                          Starting Trial...
                        </>
                      ) : (
                        'Start 14-Day Free Trial'
                      )}
                    </Button>
                  </div>
                )}

                {/* Upgrade / Subscribe options */}
                {(!isCustom || canResubscribe) && (
                  <div className="border-t pt-4 space-y-2">
                    {!awaitsPayment && plans.filter(p => !p.free && p.slug !== 'custom').map(plan => {
                      const isCurrent = plan.slug === currentPlanSlug
                      const hasStripeSubscription = !!billing?.stripe_customer_id && !!billing?.current_period_end
                      if (isCurrent && hasStripeSubscription && !canResubscribe) return null

                      return (
                        <Button
                          key={plan.id}
                          className="w-full"
                          onClick={() => plan.stripe_price_id && checkoutMutation.mutate(priceIdFor(plan, interval))}
                          disabled={checkoutMutation.isPending || !plan.stripe_price_id}
                        >
                          {isCurrent || canResubscribe
                            ? `Subscribe to ${plan.name} -- ${planPrice(plan, interval)}`
                            : `Upgrade to ${plan.name} -- ${planPrice(plan, interval)}`}
                        </Button>
                      )
                    })}

                    {/* Task 5: Contact Sales button/form */}
                    {!showContactForm ? (
                      <Button
                        variant="outline"
                        className="w-full"
                        onClick={() => setShowContactForm(true)}
                      >
                        Contact Sales for Custom Plan
                      </Button>
                    ) : null}
                  </div>
                )}

                {/* Task 5: Contact Sales Form */}
                {showContactForm && !contactSubmitted && (
                  <div className="border-t pt-4 space-y-3">
                    <div className="flex items-center justify-between">
                      <p className="text-sm font-medium">Contact Sales</p>
                      <button
                        onClick={() => setShowContactForm(false)}
                        className="text-sm text-muted-foreground hover:text-foreground"
                      >
                        Cancel
                      </button>
                    </div>
                    <div className="space-y-2">
                      <div>
                        <Label htmlFor="contact-name">Name</Label>
                        <Input
                          id="contact-name"
                          value={contactForm.name}
                          onChange={(e) => setContactForm(prev => ({ ...prev, name: e.target.value }))}
                          placeholder="Your name"
                        />
                      </div>
                      <div>
                        <Label htmlFor="contact-company">Company</Label>
                        <Input
                          id="contact-company"
                          value={contactForm.company}
                          onChange={(e) => setContactForm(prev => ({ ...prev, company: e.target.value }))}
                          placeholder="Company name"
                        />
                      </div>
                      <div>
                        <Label htmlFor="contact-email">Email</Label>
                        <Input
                          id="contact-email"
                          type="email"
                          value={contactForm.email}
                          onChange={(e) => setContactForm(prev => ({ ...prev, email: e.target.value }))}
                          placeholder="you@company.com"
                        />
                      </div>
                      <div>
                        <Label htmlFor="contact-users">Number of Users</Label>
                        <Input
                          id="contact-users"
                          type="number"
                          value={contactForm.user_count}
                          onChange={(e) => setContactForm(prev => ({ ...prev, user_count: e.target.value }))}
                          placeholder="e.g. 25"
                        />
                      </div>
                      <div>
                        <Label htmlFor="contact-message">Message</Label>
                        <Textarea
                          id="contact-message"
                          value={contactForm.message}
                          onChange={(e) => setContactForm(prev => ({ ...prev, message: e.target.value }))}
                          placeholder="Tell us about your needs..."
                          rows={3}
                        />
                      </div>
                      <Button
                        className="w-full"
                        onClick={() => contactSalesMutation.mutate(contactForm)}
                        disabled={
                          contactSalesMutation.isPending ||
                          !contactForm.name.trim() ||
                          !contactForm.email.trim()
                        }
                      >
                        {contactSalesMutation.isPending ? (
                          <>
                            <RefreshCw className="mr-2 h-4 w-4 animate-spin" />
                            Sending...
                          </>
                        ) : (
                          <>
                            <Send className="mr-2 h-4 w-4" />
                            Send Message
                          </>
                        )}
                      </Button>
                    </div>
                  </div>
                )}

                {/* Task 5: Contact Sales success state */}
                {contactSubmitted && (
                  <div className="border-t pt-4">
                    <div className="rounded-lg bg-status-positive-subtle border border-status-positive-border p-4 text-center">
                      <CheckCircle2 className="h-8 w-8 text-status-positive-text mx-auto mb-2" />
                      <p className="text-status-positive-text font-medium">
                        Thanks! We will be in touch shortly.
                      </p>
                      <button
                        onClick={() => {
                          setContactSubmitted(false)
                          setShowContactForm(false)
                        }}
                        className="text-sm text-status-positive-text hover:text-status-positive-text mt-2"
                      >
                        Done
                      </button>
                    </div>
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
                      {billing?.current_period_end && !needsNewSubscription(status)
                        ? formatDate(billing.current_period_end)
                        : '\u2014'}
                    </span>
                  </div>
                  <div className="flex items-center justify-between">
                    <span className="text-sm text-muted-foreground">Customer ID</span>
                    <span className="text-sm font-mono text-muted-foreground">
                      {billing?.stripe_customer_id ? '\u00b7\u00b7\u00b7' : '\u2014'}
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
                    <p className="text-sm text-muted-foreground">Need more than your plan includes?</p>
                    <Button
                      variant="outline"
                      size="sm"
                      onClick={() => setShowContactForm(true)}
                    >
                      <Mail className="mr-2 h-4 w-4" />
                      Contact Sales
                    </Button>
                  </div>
                ) : null}
              </CardContent>
            </Card>
          </div>
        </TabsContent>

        {/* -- Usage & Limits Tab -- */}
        <TabsContent value="usage" className="space-y-4 mt-4">
          <div className="grid gap-4 md:grid-cols-2">
            {/* Usage This Month */}
            <Card>
              <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
                <CardTitle className="flex items-center gap-2">
                  <TrendingUp className="h-5 w-5" />
                  Usage This Month
                </CardTitle>
                <span className="flex items-center gap-1.5 text-xs text-status-positive-text">
                  <Activity className="h-3 w-3" />
                  Real-time
                </span>
              </CardHeader>
              <CardContent className="space-y-4">
                <div className="space-y-3">
                  <UsageRow
                    label="AI Generations"
                    used={usage?.ai_requests_used || 0}
                    limit={usage?.ai_requests_limit}
                  />
                  <UsageRow
                    label="Team Members"
                    used={usage?.members_used || 0}
                    limit={usage?.members_limit}
                    showBar
                  />
                  <UsageRow
                    label="Integrations"
                    used={usage?.integrations_used || 0}
                    limit={usage?.integrations_limit}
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
                  <LimitRow label="Active Campaigns" field="campaigns" plans={plans} />
                  <LimitRow label="Drafts/Month" field="drafts" plans={plans} />
                  <LimitRow label="Assets" field="assets" plans={plans} />
                  <LimitRow label="Integrations" field="integrations" plans={plans} />
                  <FeatureRow label="Posting to X" feature="x_publishing" plans={plans} />
                  <FeatureRow label="Your own short-link domain" feature="branded_short_links" plans={plans} />
                  <FeatureRow label="No “Posted via Olli Social” line" feature="remove_olli_signoff" plans={plans} />
                  <FeatureRow label="Scheduled Link in bio links" feature="bio_scheduling" plans={plans} />
                </TableBody>
              </Table>
            </CardContent>
          </Card>
        </TabsContent>

        {/* -- Billing History Tab -- */}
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
                          {formatDate(invoice.period_start)} -- {formatDate(invoice.period_end)}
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

        {/* -- Team Usage Tab -- */}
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
                            <p className="font-medium">{member.display_name || '\u2014'}</p>
                            <p className="text-xs text-muted-foreground">{member.email}</p>
                          </div>
                        </TableCell>
                        <TableCell className="capitalize">{member.role}</TableCell>
                        <TableCell className="text-right">{member.request_count}</TableCell>
                        <TableCell className="text-right">{(member.total_tokens ?? 0).toLocaleString()}</TableCell>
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
    </BillingErrorBoundary>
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
  limit: number | null | undefined
  showBar?: boolean
}) {
  const pct = limit && limit > 0 ? Math.min(100, (used / limit) * 100) : 0

  return (
    <div className="space-y-1">
      <div className="flex items-center justify-between text-sm">
        <span className="text-muted-foreground">{label}</span>
        <span className="font-medium tabular-nums">
          {used.toLocaleString()} / {isUnlimited(limit) ? '\u221e' : limit.toLocaleString()}
        </span>
      </div>
      {showBar && !isUnlimited(limit) && (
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

function FeatureRow({
  label,
  feature,
  plans,
}: {
  label: string
  feature: string
  plans: SubscriptionPlan[]
}) {
  return (
    <TableRow>
      <TableCell className="font-medium">{label}</TableCell>
      {plans.map(plan => (
        <TableCell key={plan.id}>
          {plan.features.includes(feature)
            ? <CheckCircle2 className="h-4 w-4 text-primary" aria-label="Included" />
            : <span aria-label="Not included">{'\u2014'}</span>}
        </TableCell>
      ))}
    </TableRow>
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
    if (plan.slug === 'custom') return '\u221e'
    const val = plan.limits[field]
    if (val === undefined) return '\u2014'
    if (isUnlimited(val)) return '\u221e'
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
