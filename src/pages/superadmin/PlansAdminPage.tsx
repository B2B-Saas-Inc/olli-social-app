import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { apiErrorMessage } from '@/utils/apiError'
import { Plus, Archive, DollarSign } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import {
  Dialog, DialogContent, DialogDescription, DialogFooter,
  DialogHeader, DialogTitle, DialogTrigger
} from '@/components/ui/dialog'
import type { SubscriptionPlan } from '@/types'

const KNOWN_FEATURES = [
  'basic_campaigns', 'basic_drafts', 'basic_calendar', 'asset_library',
  'advanced_campaigns', 'team_management', 'analytics', 'integrations',
  'amplification', 'leaderboard', 'ai_content_generation',
  'prospecting_basic', 'prospecting_advanced', 'custom_domain',
  'priority_support', 'api_access', 'sso', 'advanced_ai',
  'white_label', 'compose', 'social_inbox', 'incentives', 'influencers',
  'x_publishing', 'branded_short_links', 'remove_olli_signoff', 'bio_scheduling',
]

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
  branded_short_links: 'Own short-link domain',
  remove_olli_signoff: 'No “Posted via Olli Social” line',
  bio_scheduling: 'Scheduled Link in bio links',
  social_inbox: 'Social Inbox',
  incentives: 'Incentives',
  influencers: 'Influencers',
}

interface CreatePlanForm {
  name: string
  slug: string
  price_per_user_cents: string
  stripe_price_id: string
  stripe_product_id: string
  features: string[]
  limits: string
}

const EMPTY_FORM: CreatePlanForm = {
  name: '',
  slug: '',
  price_per_user_cents: '0',
  stripe_price_id: '',
  stripe_product_id: '',
  features: [],
  limits: '{\n  "ai_generations": 100,\n  "members": 3,\n  "campaigns": 5,\n  "drafts": 50,\n  "assets": 100,\n  "integrations": 2\n}',
}

export default function PlansAdminPage() {
  const queryClient = useQueryClient()
  const [showCreate, setShowCreate] = useState(false)
  const [form, setForm] = useState<CreatePlanForm>({ ...EMPTY_FORM })
  const [limitsError, setLimitsError] = useState<string | null>(null)

  const plansQ = useQuery({
    queryKey: ['admin', 'subscription_plans'],
    queryFn: () => adminApi.listPlans(),
  })

  const createMut = useMutation({
    mutationFn: (data: Record<string, unknown>) => adminApi.createPlan(data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'subscription_plans'] })
      toast.success('Plan created successfully')
      setShowCreate(false)
      setForm({ ...EMPTY_FORM })
    },
    onError: (error) => {
      const message = apiErrorMessage(error, 'Failed to create plan')
      const details = (error as { response?: { data?: { error?: { details?: string[] } } } }).response?.data?.error?.details
      toast.error(details ? `${message}: ${details.join(', ')}` : message)
    },
  })

  const archiveMut = useMutation({
    mutationFn: ({ id }: { id: string }) => adminApi.updatePlan(id, { active: false }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'subscription_plans'] })
      toast.success('Plan archived')
    },
    onError: () => toast.error('Failed to archive plan'),
  })

  const restoreMut = useMutation({
    mutationFn: ({ id }: { id: string }) => adminApi.updatePlan(id, { active: true }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'subscription_plans'] })
      toast.success('Plan restored')
    },
    onError: () => toast.error('Failed to restore plan'),
  })

  const plans: SubscriptionPlan[] = plansQ.data || []

  const handleCreate = () => {
    // Validate limits JSON
    let parsedLimits: Record<string, number>
    try {
      parsedLimits = JSON.parse(form.limits)
      setLimitsError(null)
    } catch {
      setLimitsError('Invalid JSON')
      return
    }

    const payload: Record<string, unknown> = {
      name: form.name,
      slug: form.slug,
      price_per_user_cents: parseInt(form.price_per_user_cents, 10) || 0,
      features: form.features,
      limits: parsedLimits,
    }
    if (form.stripe_price_id.trim()) payload.stripe_price_id = form.stripe_price_id
    if (form.stripe_product_id.trim()) payload.stripe_product_id = form.stripe_product_id

    createMut.mutate(payload)
  }

  const toggleFeature = (feature: string) => {
    setForm(prev => ({
      ...prev,
      features: prev.features.includes(feature)
        ? prev.features.filter(f => f !== feature)
        : [...prev.features, feature],
    }))
  }

  return (
    <div>
      <div className="flex items-center justify-between mb-6">
        <div>
          <h1 className="text-2xl font-bold">Subscription Plans</h1>
          <p className="text-sm text-muted-foreground mt-1">Manage subscription plans and pricing</p>
        </div>
        <Dialog open={showCreate} onOpenChange={setShowCreate}>
          <DialogTrigger asChild>
            <Button><Plus className="h-4 w-4 mr-2" /> Create Plan</Button>
          </DialogTrigger>
          <DialogContent className="max-w-2xl max-h-[90vh] overflow-y-auto">
            <DialogHeader>
              <DialogTitle>Create Subscription Plan</DialogTitle>
              <DialogDescription>Add a new subscription plan. Configure pricing, features, and limits.</DialogDescription>
            </DialogHeader>
            <div className="space-y-4 py-4">
              <div className="grid grid-cols-2 gap-4">
                <div>
                  <Label>Name</Label>
                  <Input
                    value={form.name}
                    onChange={(e) => setForm(prev => ({ ...prev, name: e.target.value }))}
                    placeholder="e.g. Pro"
                  />
                </div>
                <div>
                  <Label>Slug</Label>
                  <Input
                    value={form.slug}
                    onChange={(e) => setForm(prev => ({ ...prev, slug: e.target.value }))}
                    placeholder="e.g. pro"
                  />
                </div>
              </div>
              <div className="grid grid-cols-3 gap-4">
                <div>
                  <Label>Price per user (cents)</Label>
                  <Input
                    type="number"
                    value={form.price_per_user_cents}
                    onChange={(e) => setForm(prev => ({ ...prev, price_per_user_cents: e.target.value }))}
                    placeholder="4900"
                  />
                  <p className="text-xs text-muted-foreground mt-1">
                    = ${((parseInt(form.price_per_user_cents, 10) || 0) / 100).toFixed(2)}/user/month
                  </p>
                </div>
                <div>
                  <Label>Stripe Price ID <span className="text-muted-foreground">(optional)</span></Label>
                  <Input
                    value={form.stripe_price_id}
                    onChange={(e) => setForm(prev => ({ ...prev, stripe_price_id: e.target.value }))}
                    placeholder="price_..."
                  />
                </div>
                <div>
                  <Label>Stripe Product ID <span className="text-muted-foreground">(optional)</span></Label>
                  <Input
                    value={form.stripe_product_id}
                    onChange={(e) => setForm(prev => ({ ...prev, stripe_product_id: e.target.value }))}
                    placeholder="prod_..."
                  />
                </div>
              </div>

              <div>
                <Label className="mb-2 block">Features</Label>
                <div className="grid grid-cols-3 gap-2 max-h-48 overflow-y-auto border rounded-md p-3">
                  {KNOWN_FEATURES.map(feature => (
                    <label key={feature} className="flex items-center gap-2 text-sm cursor-pointer">
                      <input
                        type="checkbox"
                        checked={form.features.includes(feature)}
                        onChange={() => toggleFeature(feature)}
                        className="rounded border-border-default"
                      />
                      {FEATURE_LABELS[feature] || feature}
                    </label>
                  ))}
                </div>
              </div>

              <div>
                <Label>Limits (JSON)</Label>
                <Textarea
                  value={form.limits}
                  onChange={(e) => {
                    setForm(prev => ({ ...prev, limits: e.target.value }))
                    setLimitsError(null)
                  }}
                  rows={6}
                  className="font-mono text-sm"
                />
                {limitsError && <p className="text-sm text-status-negative-text mt-1">{limitsError}</p>}
              </div>
            </div>
            <DialogFooter>
              <Button variant="outline" onClick={() => setShowCreate(false)}>Cancel</Button>
              <Button
                onClick={handleCreate}
                disabled={!form.name.trim() || !form.slug.trim() || createMut.isPending}
              >
                {createMut.isPending ? 'Creating...' : 'Create Plan'}
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      </div>

      <Card>
        <CardContent className="p-0">
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Name</TableHead>
                <TableHead>Slug</TableHead>
                <TableHead>Price</TableHead>
                <TableHead>Features</TableHead>
                <TableHead>Status</TableHead>
                <TableHead className="text-right">Actions</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {plans.length === 0 ? (
                <TableRow>
                  <TableCell colSpan={6} className="text-center text-muted-foreground py-8">
                    {plansQ.isLoading ? 'Loading plans...' : 'No subscription plans configured.'}
                  </TableCell>
                </TableRow>
              ) : (
                plans.map((plan) => (
                  <TableRow key={plan.id}>
                    <TableCell className="font-medium">{plan.name}</TableCell>
                    <TableCell className="font-mono text-sm text-muted-foreground">{plan.slug}</TableCell>
                    <TableCell>
                      {plan.free ? (
                        <span className="text-muted-foreground">Free</span>
                      ) : (
                        <div className="flex items-center gap-1">
                          <DollarSign className="h-3 w-3 text-muted-foreground" />
                          <span>{(plan.price_per_user_cents / 100).toFixed(2)}/user/mo</span>
                        </div>
                      )}
                    </TableCell>
                    <TableCell>
                      <div className="flex flex-wrap gap-1 max-w-[250px]">
                        {plan.features.slice(0, 4).map(f => (
                          <Badge key={f} variant="secondary" className="text-xs">
                            {FEATURE_LABELS[f] || f}
                          </Badge>
                        ))}
                        {plan.features.length > 4 && (
                          <Badge variant="outline" className="text-xs">
                            +{plan.features.length - 4} more
                          </Badge>
                        )}
                      </div>
                    </TableCell>
                    <TableCell>
                      {plan.active ? (
                        <Badge variant="default">Active</Badge>
                      ) : (
                        <Badge variant="destructive">Archived</Badge>
                      )}
                    </TableCell>
                    <TableCell className="text-right">
                      {plan.active ? (
                        <Button
                          variant="outline"
                          size="sm"
                          onClick={() => {
                            if (confirm(`Archive plan "${plan.name}"? It will no longer be available for new subscriptions.`)) {
                              archiveMut.mutate({ id: plan.id })
                            }
                          }}
                          disabled={archiveMut.isPending}
                        >
                          <Archive className="h-4 w-4 mr-1" />
                          Archive
                        </Button>
                      ) : (
                        <Button
                          variant="outline"
                          size="sm"
                          onClick={() => restoreMut.mutate({ id: plan.id })}
                          disabled={restoreMut.isPending}
                        >
                          Restore
                        </Button>
                      )}
                    </TableCell>
                  </TableRow>
                ))
              )}
            </TableBody>
          </Table>
        </CardContent>
      </Card>
    </div>
  )
}
