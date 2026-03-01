import { create } from 'zustand'
import type { PlanFeatures, PlanUsage, ModuleFlags } from '@/types'

interface PlanState {
  features: PlanFeatures | null
  usage: PlanUsage | null
  plan: string | null
  flags: ModuleFlags | null
  setFeatures: (features: PlanFeatures) => void
  setUsage: (usage: PlanUsage) => void
  setPlan: (plan: string) => void
  setFlags: (flags: ModuleFlags) => void
  clear: () => void
}

export const usePlanStore = create<PlanState>()((set) => ({
  features: null,
  usage: null,
  plan: null,
  flags: null,

  setFeatures: (features: PlanFeatures) => set({ features }),
  setUsage: (usage: PlanUsage) => set({ usage }),
  setPlan: (plan: string) => set({ plan }),
  setFlags: (flags: ModuleFlags) => set({ flags }),
  clear: () => set({ features: null, usage: null, plan: null, flags: null }),
}))
