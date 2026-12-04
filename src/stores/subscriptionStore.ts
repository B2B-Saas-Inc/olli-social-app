import { create } from 'zustand'

interface SubscriptionState {
  // Workspace id or slug, as it appeared in the refused request, to the time it was first refused.
  blockedSince: Record<string, number>
  markBlocked: (ref: string) => void
  clearBlocked: (refs: string[]) => void
}

// Held in memory only: a reload asks the API again.
export const useSubscriptionStore = create<SubscriptionState>()((set) => ({
  blockedSince: {},

  markBlocked: (ref) =>
    set((state) =>
      state.blockedSince[ref] ? state : { blockedSince: { ...state.blockedSince, [ref]: Date.now() } }
    ),

  clearBlocked: (refs) =>
    set((state) => {
      const blockedSince = { ...state.blockedSince }
      for (const ref of refs) delete blockedSince[ref]
      return { blockedSince }
    }),
}))
