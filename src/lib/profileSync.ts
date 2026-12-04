// Keeps the stored user in step with GET /v1/profile, so a change made through the
// API or MCP shows without signing out.
import type { QueryClient } from '@tanstack/react-query'
import type { User } from '../types'

const PROFILE_QUERY_KEY = ['profile']

export function profileQueryOptions(fetchProfile: () => Promise<User>, storeUser: (user: User) => void) {
  return {
    queryKey: PROFILE_QUERY_KEY,
    // The store is written here, once per response. Copying the query's data into it
    // instead would let a component that mounts later put a cached profile over a newer one.
    queryFn: async ({ signal }: { signal: AbortSignal }) => {
      const profile = await fetchProfile()
      // Cancelled by a save or a sign-out while the request was on its way
      if (!signal.aborted) storeUser(profile)
      return profile
    },
  }
}

export async function storeSavedProfile(queryClient: QueryClient, saved: User, storeUser: (user: User) => void) {
  // A read still on its way may answer with the values from before the save
  await queryClient.cancelQueries({ queryKey: PROFILE_QUERY_KEY })
  queryClient.setQueryData(PROFILE_QUERY_KEY, saved)
  storeUser(saved)
}
