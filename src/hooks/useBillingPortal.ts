import { useMutation } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { billingApi } from '@/api/billing'

// Opens the Stripe portal in this tab: a window opened after the request returns
// is often swallowed by a popup blocker, and this is the way out of a refusal.
export function useBillingPortal(workspaceId: string) {
  return useMutation({
    mutationFn: () => billingApi.portal(workspaceId),
    onSuccess: (data) => {
      if (data.url) window.location.assign(data.url)
    },
    onError: () => toast.error('Failed to open billing portal.'),
  })
}
