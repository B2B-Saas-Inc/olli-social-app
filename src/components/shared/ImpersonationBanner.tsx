import { useImpersonation } from '@/hooks/useImpersonation'
import { Shield, X } from 'lucide-react'

export function ImpersonationBanner() {
  const {
    isImpersonating,
    impersonatedUser,
    workspaceName,
    formattedTime,
    timeRemaining,
    stopImpersonating,
  } = useImpersonation()

  if (!isImpersonating) return null

  const isUrgent = timeRemaining > 0 && timeRemaining <= 300 // last 5 minutes

  return (
    <div
      className={`flex items-center justify-between px-4 py-2 text-sm font-medium text-text-on-brand z-50 ${
        isUrgent
          ? 'bg-status-negative-fill'
          : 'bg-status-warning-icon'
      }`}
    >
      <div className="flex items-center gap-2">
        <Shield className="h-4 w-4 flex-shrink-0" />
        <span>
          Impersonating <strong>{impersonatedUser ?? 'unknown user'}</strong>
          {workspaceName && (
            <> in <strong>{workspaceName}</strong></>
          )}
        </span>
        {timeRemaining > 0 && (
          <span className="ml-2 rounded bg-surface-raised/20 px-2 py-0.5 text-xs font-mono tabular-nums">
            {formattedTime} remaining
          </span>
        )}
      </div>
      <button
        onClick={stopImpersonating}
        className="flex items-center gap-1 rounded bg-surface-raised/20 px-3 py-1 text-sm font-medium text-text-on-brand hover:bg-surface-raised/30 transition-colors"
      >
        <X className="h-3.5 w-3.5" />
        Stop Impersonating
      </button>
    </div>
  )
}
