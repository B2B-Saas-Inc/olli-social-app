import { type ReactNode, type ComponentType } from 'react'
import { useFeatureEnabled, useWithinLimit, usePlanFeatures } from '@/hooks/usePlanFeatures'
import { useWorkspace } from '@/hooks/useWorkspace'
import { UpgradePrompt } from './UpgradePrompt'
import { LoadingSpinner } from './LoadingSpinner'

import type { PlanFeatures } from '@/types'

// ── Basic FeatureGate ──
interface FeatureGateProps {
  feature: string
  children: ReactNode
  fallback?: ReactNode
}

export function FeatureGate({ feature, children, fallback }: FeatureGateProps) {
  const { workspaceSlug } = useWorkspace()
  const enabled = useFeatureEnabled(workspaceSlug, feature)

  if (!enabled) {
    if (fallback !== undefined) {
      return <>{fallback}</>
    }
    return null
  }

  return <>{children}</>
}

// ── Usage FeatureGate ──
interface UsageFeatureGateProps {
  feature: string
  children: ReactNode
  fallback?: ReactNode
}

export function UsageFeatureGate({ feature, children, fallback }: UsageFeatureGateProps) {
  const { workspaceSlug } = useWorkspace()
  const enabled = useFeatureEnabled(workspaceSlug, feature)
  const withinLimit = useWithinLimit(workspaceSlug, feature)
  const { usage, features, isLoading } = usePlanFeatures(workspaceSlug)

  if (isLoading) {
    return <LoadingSpinner size="sm" />
  }

  if (!enabled) {
    if (fallback !== undefined) return <>{fallback}</>
    return null
  }

  // Determine usage for display
  const usageInfo = getUsageInfo(feature, usage, features)

  return (
    <div>
      {usageInfo && (
        <div className="mb-3">
          <div className="flex items-center justify-between text-xs text-muted-foreground mb-1">
            <span>{usageInfo.label}</span>
            <span>
              {usageInfo.used} / {usageInfo.limit === null ? 'Unlimited' : usageInfo.limit}
            </span>
          </div>
          {usageInfo.limit !== null && (
            <div className="w-full bg-surface-skeleton rounded-full h-1.5">
              <div
                className={`h-1.5 rounded-full transition-all ${
                  usageInfo.percentage > 90
                    ? 'bg-status-negative-fill'
                    : usageInfo.percentage > 70
                      ? 'bg-status-warning-icon'
                      : 'bg-primary'
                }`}
                style={{ width: `${Math.min(100, usageInfo.percentage)}%` }}
              />
            </div>
          )}
        </div>
      )}
      {withinLimit ? (
        <>{children}</>
      ) : (
        fallback || (
          <div className="rounded-lg border border-status-warning-border bg-status-warning-subtle p-4 text-center">
            <p className="text-sm font-medium text-status-warning-text">Usage limit reached</p>
            <p className="text-xs text-status-warning-text mt-1">
              Upgrade your plan to continue using this feature.
            </p>
          </div>
        )
      )}
    </div>
  )
}

// ── Enhanced FeatureGate (with upgrade overlay) ──
interface EnhancedFeatureGateProps {
  feature: string
  children: ReactNode
  upgradeMessage?: string
}

export function EnhancedFeatureGate({
  feature,
  children,
  upgradeMessage,
}: EnhancedFeatureGateProps) {
  const { workspaceSlug, workspace } = useWorkspace()
  const enabled = useFeatureEnabled(workspaceSlug, feature)

  if (enabled) {
    return <>{children}</>
  }

  return (
    <div className="relative">
      <div className="pointer-events-none opacity-40 blur-[1px]">{children}</div>
      <div className="absolute inset-0 flex items-center justify-center bg-surface-raised/60 backdrop-blur-sm rounded-lg">
        <UpgradePrompt
          variant="inline"
          feature={feature}
          currentPlan={workspace?.current_plan_name || 'free'}
          requiredPlan="team"
          message={upgradeMessage}
        />
      </div>
    </div>
  )
}

// ── HOC: withFeatureGate ──
export function withFeatureGate<T extends object>(
  Component: ComponentType<T>,
  feature: string
): ComponentType<T> {
  function WrappedComponent(props: T) {
    return (
      <FeatureGate feature={feature}>
        <Component {...props} />
      </FeatureGate>
    )
  }
  WrappedComponent.displayName = `WithFeatureGate(${Component.displayName || Component.name || 'Component'})`
  return WrappedComponent
}

// ── Usage helpers ──
function getUsageInfo(
  feature: string,
  usage: { members: number; ai_requests_this_month: number; campaigns: number } | null,
  features: PlanFeatures | null
): { label: string; used: number; limit: number | null; percentage: number } | null {
  if (!usage || !features) return null

  const featureUsageMap: Record<string, { label: string; usageKey: keyof typeof usage; limitKey: 'max_members' | 'max_ai_requests_per_month' | 'max_campaigns' }> = {
    max_members: { label: 'Members', usageKey: 'members', limitKey: 'max_members' },
    max_ai_requests_per_month: {
      label: 'AI Requests',
      usageKey: 'ai_requests_this_month',
      limitKey: 'max_ai_requests_per_month',
    },
    max_campaigns: { label: 'Campaigns', usageKey: 'campaigns', limitKey: 'max_campaigns' },
  }

  const mapping = featureUsageMap[feature]
  if (!mapping) return null

  const used = usage[mapping.usageKey]
  const limit = features[mapping.limitKey]

  return {
    label: mapping.label,
    used,
    limit,
    percentage: limit ? Math.round((used / limit) * 100) : 0,
  }
}
