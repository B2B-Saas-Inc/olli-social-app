import { create } from 'zustand'
import type { PlanFeatures, PlanUsage } from '@/types'

interface PlanState {
  features: PlanFeatures | null
  usage: PlanUsage | null
  plan: string | null
  setFeatures: (features: PlanFeatures) => void
  setUsage: (usage: PlanUsage) => void
  setPlan: (plan: string) => void
  clear: () => void
}

export const usePlanStore = create<PlanState>()((set) => ({
  features: null,
  usage: null,
  plan: null,

  setFeatures: (features: PlanFeatures) => set({ features }),
  setUsage: (usage: PlanUsage) => set({ usage }),
  setPlan: (plan: string) => set({ plan }),
  clear: () => set({ features: null, usage: null, plan: null }),
}))
