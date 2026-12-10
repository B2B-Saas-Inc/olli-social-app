import { useState, useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { useWorkspace } from '@/hooks/useWorkspace'
import { BILLING_PATH } from '@/utils/subscription'
import { Button } from '@/components/ui/button'
import { X, Sparkles } from 'lucide-react'

const TRIAL_BANNER_DISMISSED_KEY = 'olli_trial_banner_dismissed'

function getDaysRemaining(endDate: string | null): number | null {
  if (!endDate) return null
  const end = new Date(endDate)
  const now = new Date()
  const diffMs = end.getTime() - now.getTime()
  const diffDays = Math.ceil(diffMs / (1000 * 60 * 60 * 24))
  return diffDays > 0 ? diffDays : 0
}

export function TrialBanner() {
  const { workspace } = useWorkspace()
  const navigate = useNavigate()
  const [isDismissed, setIsDismissed] = useState(false)

  // Check localStorage on mount
  useEffect(() => {
    const dismissedFor = localStorage.getItem(TRIAL_BANNER_DISMISSED_KEY)
    if (dismissedFor === workspace?.id) {
      setIsDismissed(true)
    }
  }, [workspace?.id])

  const isOnTrial =
    workspace?.settings?.subscription_status === 'trialing' ||
    workspace?.current_plan_name?.toLowerCase().includes('trial')
  const trialEndDate = workspace?.settings?.trial_end_date as string | null
  const daysRemaining = getDaysRemaining(trialEndDate)

  if (!isOnTrial || isDismissed || daysRemaining === null) {
    return null
  }

  const handleDismiss = () => {
    setIsDismissed(true)
    if (workspace?.id) {
      localStorage.setItem(TRIAL_BANNER_DISMISSED_KEY, workspace.id)
    }
  }

  const handleUpgrade = () => {
    navigate(BILLING_PATH)
  }

  const urgencyClass =
    daysRemaining <= 3
      ? 'bg-status-negative-fill'
      : daysRemaining <= 7
        ? 'bg-status-warning-icon'
        : 'bg-primary'

  return (
    <div className={`sticky top-0 z-50 ${urgencyClass} text-text-on-brand`}>
      <div className="flex items-center justify-between px-4 py-2">
        <div className="flex items-center gap-2">
          <Sparkles className="h-4 w-4" />
          <span className="text-sm font-medium">
            {daysRemaining === 0
              ? 'Your trial expires today!'
              : daysRemaining === 1
                ? 'Your trial expires tomorrow!'
                : `Your trial ends in ${daysRemaining} days.`}
          </span>
          <span className="text-sm opacity-90">
            Upgrade now to keep all your features.
          </span>
        </div>
        <div className="flex items-center gap-2">
          <Button
            size="sm"
            variant="secondary"
            onClick={handleUpgrade}
            className="h-7 text-xs font-medium"
          >
            Upgrade Now
          </Button>
          <button
            onClick={handleDismiss}
            className="rounded-full p-1 hover:bg-surface-raised/20 transition-colors"
            aria-label="Dismiss trial banner"
          >
            <X className="h-3.5 w-3.5" />
          </button>
        </div>
      </div>
    </div>
  )
}
