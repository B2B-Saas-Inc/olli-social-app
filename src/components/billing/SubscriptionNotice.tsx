import { Link, useLocation } from 'react-router-dom'
import { CreditCard, ExternalLink, Lock } from 'lucide-react'
import { useBillingPortal } from '@/hooks/useBillingPortal'
import { useRole } from '@/hooks/useRole'
import { useWorkspace } from '@/hooks/useWorkspace'
import { Button } from '@/components/ui/button'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { BILLING_PATH, needsPaymentUpdate, subscriptionProblem } from '@/utils/subscription'

interface SubscriptionNoticeProps {
  // 'page' stands in for a page that cannot load; 'banner' sits above one that can.
  variant: 'page' | 'banner'
  status: string | null | undefined
  isLoadingStatus: boolean
}

export function SubscriptionNotice({ variant, status, isLoadingStatus }: SubscriptionNoticeProps) {
  const { workspace, workspaceId } = useWorkspace()
  const { isAdmin, isLoading: isLoadingRole } = useRole()
  const { pathname, search } = useLocation()
  const onBilling = pathname === '/settings' && new URLSearchParams(search).get('tab') === 'billing'
  const portal = useBillingPortal(workspaceId)

  if (isLoadingStatus || isLoadingRole) {
    return variant === 'page' ? <LoadingSpinner /> : null
  }

  const { title, adminHelp } = subscriptionProblem(status)
  const help = isAdmin ? adminHelp : 'Ask a workspace admin to restore access from Billing.'
  const reassurance = `Nothing in ${workspace?.name ?? 'this workspace'} has been deleted.`

  const actions = isAdmin && (
    <div className="flex flex-wrap justify-center gap-2">
      {needsPaymentUpdate(status) && (
        <Button size="sm" onClick={() => portal.mutate()} disabled={portal.isPending}>
          <CreditCard className="mr-2 h-4 w-4" />
          Update payment method
          <ExternalLink className="ml-2 h-3 w-3" />
        </Button>
      )}
      {!onBilling && (
        <Button asChild size="sm" variant={needsPaymentUpdate(status) ? 'outline' : 'default'}>
          <Link to={BILLING_PATH}>Go to Billing</Link>
        </Button>
      )}
    </div>
  )

  if (variant === 'banner') {
    return (
      <div
        role="alert"
        className="flex flex-wrap items-center justify-between gap-3 border-b border-status-warning-border bg-status-warning-subtle px-6 py-3 text-status-warning-text"
      >
        <p className="text-sm">
          <strong className="font-semibold">{title}.</strong> {help} {reassurance}
        </p>
        {actions}
      </div>
    )
  }

  return (
    <div role="alert" className="mx-auto flex max-w-md flex-col items-center py-16 text-center">
      <div className="mb-4 flex h-14 w-14 items-center justify-center rounded-full bg-status-warning-subtle">
        <Lock className="h-6 w-6 text-status-warning-text" />
      </div>
      <h1 className="text-xl font-semibold">{title}</h1>
      <p className="mt-2 text-sm text-muted-foreground">
        {help} {reassurance}
      </p>
      {actions && <div className="mt-6">{actions}</div>}
    </div>
  )
}
