import { QueryClient } from '@tanstack/react-query'
import { isSubscriptionRequiredError } from '@/utils/subscription'

export const queryClient = new QueryClient({
defaultOptions: {
queries: {
staleTime: 1000 * 60 * 2, // 2 minutes
retry: (failureCount, error) => !isSubscriptionRequiredError(error) && failureCount < 1,
refetchOnWindowFocus: false,
},
mutations: {
retry: 0,
},
},
})

