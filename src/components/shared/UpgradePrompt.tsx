import { BILLING_PATH } from '@/utils/subscription'
import { useNavigate } from 'react-router-dom'
import { useWorkspace } from '@/hooks/useWorkspace'
import { Button } from '@/components/ui/button'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogDescription,
} from '@/components/ui/dialog'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Check, ArrowRight, Lock, Sparkles } from 'lucide-react'

interface UpgradePromptProps {
  variant: 'modal' | 'inline'
  feature: string
  currentPlan: string
  requiredPlan: string
  message?: string
  open?: boolean
  onOpenChange?: (open: boolean) => void
}

const PLAN_FEATURES: Record<string, string[]> = {
  free: [
    '1 user',
    'Basic content creation',
    '1 active campaign',
    '100 AI requests per month',
    'Community support',
  ],
  team: [
    '3 users included, +$29/month each',
    '5,000 AI requests per month',
    'Avatar chat assistant',
    'LinkedIn messaging',
    'Posting to X',
    'No “Posted via Olli Social” line',
    'Advanced analytics',
    'Priority support',
    '5 active campaigns',
  ],
  custom: [
    'Everything in Team',
    'Custom integrations',
    'Dedicated account manager',
    'Custom feature development',
    'SLA guarantee',
    'SSO / SAML',
  ],
}

function featureLabel(feature: string): string {
  const labels: Record<string, string> = {
    ai_content_generation: 'AI Content Generation',
    avatar_chat: 'Avatar Chat Assistant',
    pixel_tracking: 'Pixel Tracking',
    linkedin_messaging: 'LinkedIn Messaging',
    x_publishing: 'Posting to X',
    branded_short_links: 'Your Own Short-Link Domain',
    studio: 'Studio templates',
    remove_olli_signoff: 'No “Posted via Olli Social” line',
    bio_scheduling: 'Scheduled Link in bio links',
    advanced_analytics: 'Advanced Analytics',
    bulk_operations: 'Bulk Operations',
    custom_integrations: 'Custom Integrations',
    priority_support: 'Priority Support',
  }
  return labels[feature] || feature.replace(/_/g, ' ').replace(/\b\w/g, (l) => l.toUpperCase())
}

function PlanComparisonCard({
  planName,
  features,
  isCurrent,
  isRequired,
  onUpgrade,
}: {
  planName: string
  features: string[]
  isCurrent: boolean
  isRequired: boolean
  onUpgrade?: () => void
}) {
  const label = planName.replace(/\b\w/g, (l) => l.toUpperCase())

  return (
    <Card className={`${isRequired ? 'border-primary ring-2 ring-primary/20' : ''}`}>
      <CardHeader className="pb-3">
        <div className="flex items-center justify-between">
          <CardTitle className="text-base">{label}</CardTitle>
          {isCurrent && (
            <span className="text-xs bg-muted px-2 py-0.5 rounded-full font-medium">
              Current
            </span>
          )}
          {isRequired && !isCurrent && (
            <span className="text-xs bg-primary/10 text-primary px-2 py-0.5 rounded-full font-medium">
              Recommended
            </span>
          )}
        </div>
      </CardHeader>
      <CardContent>
        <ul className="space-y-2 mb-4">
          {features.map((f) => (
            <li key={f} className="flex items-start gap-2 text-sm">
              <Check className="h-4 w-4 text-status-positive-text mt-0.5 flex-shrink-0" />
              <span>{f}</span>
            </li>
          ))}
        </ul>
        {isRequired && !isCurrent && onUpgrade && (
          <Button onClick={onUpgrade} className="w-full" size="sm">
            Upgrade to {label}
            <ArrowRight className="h-4 w-4 ml-1" />
          </Button>
        )}
      </CardContent>
    </Card>
  )
}

function InlineUpgradePrompt({
  feature,
  currentPlan,
  requiredPlan,
  message,
}: {
  feature: string
  currentPlan: string
  requiredPlan: string
  message?: string
}) {
  const { workspace } = useWorkspace()
  const navigate = useNavigate()

  return (
    <div className="flex flex-col items-center text-center p-6 max-w-sm">
      <div className="flex h-12 w-12 items-center justify-center rounded-full bg-primary/10 mb-3">
        <Lock className="h-6 w-6 text-primary" />
      </div>
      <h3 className="text-base font-semibold text-foreground">
        Upgrade to unlock {featureLabel(feature)}
      </h3>
      <p className="mt-1 text-sm text-muted-foreground">
        {message ||
          `This feature is available on the ${requiredPlan.replace(/\b\w/g, (l) => l.toUpperCase())} plan and above.`}
      </p>
      <Button
        className="mt-4"
        size="sm"
        onClick={() => navigate(BILLING_PATH)}
      >
        <Sparkles className="h-4 w-4 mr-1" />
        Upgrade Now
      </Button>
      <p className="mt-2 text-xs text-muted-foreground">
        Currently on: {currentPlan.replace(/\b\w/g, (l) => l.toUpperCase())}
      </p>
    </div>
  )
}

function ModalUpgradePrompt({
  feature,
  currentPlan,
  requiredPlan,
  message,
  open,
  onOpenChange,
}: {
  feature: string
  currentPlan: string
  requiredPlan: string
  message?: string
  open: boolean
  onOpenChange: (open: boolean) => void
}) {
  const { workspace } = useWorkspace()
  const navigate = useNavigate()

  const handleUpgrade = () => {
    onOpenChange(false)
    navigate(BILLING_PATH)
  }

  const plans = ['free', 'team', 'custom']

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-2xl">
        <DialogHeader>
          <DialogTitle>Upgrade to unlock {featureLabel(feature)}</DialogTitle>
          <DialogDescription>
            {message ||
              `The ${featureLabel(feature)} feature requires a higher plan. Compare plans below.`}
          </DialogDescription>
        </DialogHeader>

        <div className="grid grid-cols-1 sm:grid-cols-3 gap-4 mt-4">
          {plans.map((plan) => (
            <PlanComparisonCard
              key={plan}
              planName={plan}
              features={PLAN_FEATURES[plan] || []}
              isCurrent={plan === currentPlan}
              isRequired={plan === requiredPlan}
              onUpgrade={handleUpgrade}
            />
          ))}
        </div>
      </DialogContent>
    </Dialog>
  )
}

export function UpgradePrompt(props: UpgradePromptProps) {
  if (props.variant === 'modal') {
    return (
      <ModalUpgradePrompt
        feature={props.feature}
        currentPlan={props.currentPlan}
        requiredPlan={props.requiredPlan}
        message={props.message}
        open={props.open ?? false}
        onOpenChange={props.onOpenChange ?? (() => {})}
      />
    )
  }

  return (
    <InlineUpgradePrompt
      feature={props.feature}
      currentPlan={props.currentPlan}
      requiredPlan={props.requiredPlan}
      message={props.message}
    />
  )
}
