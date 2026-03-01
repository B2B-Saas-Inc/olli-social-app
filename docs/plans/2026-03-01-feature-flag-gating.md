# Feature Flag Module Gating Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Wire 8 Flipper feature flags to actually gate sidebar nav items and routes so superadmins can enable/disable platform modules per workspace.

**Architecture:** The existing `PlanFeaturesController#show` response is extended with a `flags` map. The frontend already fetches this endpoint on load and stores results in Zustand — we add `flags` to that store and add a `useModuleFlag` hook. The Sidebar filters nav items by their flag, and a `FlaggedRoute` wrapper redirects direct URL access when a flag is off.

**Tech Stack:** Rails 8, Flipper (ActiveRecord adapter), React 18, Zustand, React Router v6, TypeScript

---

## Flag Definitions

| Flag key | Nav label | Route path |
|---|---|---|
| `amplify` | Amplification | `amplification` |
| `analytics` | Analytics | `analytics` |
| `incentives` | Incentives | `incentives` |
| `influencers` | Influencer | `influencer` |
| `leaderboard` | Leaderboard | `leaderboard` |
| `prospecting` | Prospecting | `prospecting` |
| `referrals` | Referrals | `referrals` |
| `social_inbox` | Inbox | `inbox` |

---

### Task 1: Replace Flipper seeds with the 8 module flags

**Files:**
- Modify: `db/seeds.rb:80-97`

**Step 1: Replace the `default_flags` array**

In `db/seeds.rb`, replace the existing `default_flags` block (lines 80-101) with:

```ruby
# ── Feature Flags ──
# Module flags — superadmins toggle these per workspace via the admin UI
module_flags = %w[
  amplify
  analytics
  incentives
  influencers
  leaderboard
  prospecting
  referrals
  social_inbox
]

# Disable/delete old flags that no longer exist
old_flags = %w[
  ai_content_generation ai_avatar_chat ai_voice_synthesis
  linkedin_integration slack_integration twitter_integration
  prospecting_pixel prospecting_enrichment amplification
  billing_enabled support_tickets domain_verification
  advanced_analytics team_management calendar asset_library
]
old_flags.each do |flag|
  feature = Flipper::Adapters::ActiveRecord::Feature.find_by(key: flag)
  feature&.destroy
end

module_flags.each do |flag|
  Flipper.enable(flag)
end

puts "  Enabled #{module_flags.length} module feature flags"
```

**Step 2: Re-seed the database**

```bash
eval "$(rbenv init - zsh)" && bundle exec rails db:seed
```

Expected output includes: `Enabled 8 module feature flags`

**Step 3: Verify flags in Rails console**

```bash
eval "$(rbenv init - zsh)" && bundle exec rails runner "puts Flipper.features.map(&:key).sort.join(', ')"
```

Expected: `amplify, analytics, incentives, influencers, leaderboard, prospecting, referrals, social_inbox`

**Step 4: Commit**

```bash
git add db/seeds.rb
git commit -m "feat: replace feature flags with 8 module flags"
```

---

### Task 2: Extend PlanFeaturesController to include module flags

**Files:**
- Modify: `app/controllers/api/v1/plan_features_controller.rb`

**Step 1: Update the controller to add flags to the response**

Replace the entire `show` action with:

```ruby
# frozen_string_literal: true

module Api
  module V1
    class PlanFeaturesController < BaseController
      MODULE_FLAGS = %w[
        amplify analytics incentives influencers
        leaderboard prospecting referrals social_inbox
      ].freeze

      # GET /api/v1/workspaces/:workspace_id/plan_features
      def show
        service = PlanFeatureService.new(current_workspace)
        raw_features = service.features

        flags = MODULE_FLAGS.each_with_object({}) do |flag, hash|
          hash[flag] = Flipper.enabled?(flag, current_workspace)
        end

        render json: {
          data: {
            plan: service.current_plan_slug,
            features: {
              ai_content_generation: raw_features[:ai_content_generation] == true,
              avatar_chat: raw_features[:avatar_chat] == true,
              pixel_tracking: raw_features[:pixel_tracking] == true,
              linkedin_messaging: raw_features[:linkedin_messaging] == true,
              advanced_analytics: raw_features.fetch(:advanced_analytics, false) == true,
              bulk_operations: raw_features.fetch(:bulk_operations, false) == true,
              custom_integrations: raw_features.fetch(:custom_integrations, false) == true,
              priority_support: raw_features.fetch(:priority_support, false) == true,
              max_members: raw_features[:max_members],
              max_ai_tokens_per_month: raw_features[:max_ai_tokens_per_month],
              max_campaigns: raw_features[:max_campaigns]
            },
            usage: service.usage_summary,
            flags: flags
          }
        }
      end
    end
  end
end
```

**Step 2: Test the endpoint manually**

```bash
# Sign in and get token
TOKEN=$(curl -s -X POST http://localhost:3000/api/v1/auth/sign_in \
  -F "user[email]=admin@olli.social" \
  -F "user[password]=password123!" \
  -D - | grep -i "^authorization:" | awk '{print $3}' | tr -d '\r\n')

curl -s "http://localhost:3000/api/v1/workspaces/olli-demo/plan_features" \
  -H "Authorization: Bearer $TOKEN" | python3 -m json.tool
```

Expected: Response contains `"flags": {"amplify": true, "analytics": true, ...}` with all 8 keys.

**Step 3: Commit**

```bash
git add app/controllers/api/v1/plan_features_controller.rb
git commit -m "feat: add module flags to plan_features endpoint"
```

---

### Task 3: Extend frontend types and Zustand store

**Files:**
- Modify: `src/types/api.ts` — add `flags` to `PlanFeaturesResponse`
- Modify: `src/stores/planStore.ts` — add `flags` field

**Step 1: Add `ModuleFlags` type and extend `PlanFeaturesResponse`**

In `src/types/api.ts`, find the `PlanFeaturesResponse` interface (around line 458) and add above it:

```typescript
export type ModuleFlags = {
  amplify: boolean
  analytics: boolean
  incentives: boolean
  influencers: boolean
  leaderboard: boolean
  prospecting: boolean
  referrals: boolean
  social_inbox: boolean
}
```

Then extend `PlanFeaturesResponse`:

```typescript
export interface PlanFeaturesResponse {
  plan: string
  features: PlanFeatures
  usage: PlanUsage
  flags: ModuleFlags
}
```

**Step 2: Extend `planStore.ts`**

Replace the full contents of `src/stores/planStore.ts` with:

```typescript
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
```

**Step 3: Commit**

```bash
git add src/types/api.ts src/stores/planStore.ts
git commit -m "feat: add ModuleFlags type and flags to plan store"
```

---

### Task 4: Store flags in usePlanFeatures + add useModuleFlag hook

**Files:**
- Modify: `src/hooks/usePlanFeatures.ts`

**Step 1: Update `usePlanFeatures` to store flags**

In `src/hooks/usePlanFeatures.ts`, find the `useEffect` that calls `setFeatures`/`setUsage`/`setPlan` and add `setFlags`:

```typescript
export function usePlanFeatures(workspaceSlug: string) {
  const { setFeatures, setUsage, setPlan, setFlags, features, usage, plan, flags } = usePlanStore()

  const query = useQuery({
    queryKey: ['plan-features', workspaceSlug],
    queryFn: () => planFeaturesApi.getFeatures(workspaceSlug),
    enabled: !!workspaceSlug,
    staleTime: 1000 * 60 * 5,
  })

  useEffect(() => {
    if (query.data) {
      setFeatures(query.data.features)
      setUsage(query.data.usage)
      setPlan(query.data.plan)
      if (query.data.flags) setFlags(query.data.flags)
    }
  }, [query.data, setFeatures, setUsage, setPlan, setFlags])

  return {
    features: query.data?.features || features,
    usage: query.data?.usage || usage,
    plan: query.data?.plan || plan,
    flags: query.data?.flags || flags,
    isLoading: query.isLoading,
    error: query.error,
    refetch: query.refetch,
  }
}
```

**Step 2: Add `useModuleFlag` hook at the bottom of the same file**

```typescript
// Returns true if module flag is enabled (fail-open: true while loading or unknown)
export function useModuleFlag(flag: string): boolean {
  const { workspaceSlug } = useWorkspace()
  const { flags, isLoading } = usePlanFeatures(workspaceSlug)

  if (isLoading || !flags) return true

  const value = (flags as Record<string, boolean>)[flag]
  return value !== false // unknown flags default to visible
}
```

Add the missing import at the top of the file:
```typescript
import { useWorkspace } from './useWorkspace'
```

**Step 3: Commit**

```bash
git add src/hooks/usePlanFeatures.ts
git commit -m "feat: store module flags in plan store, add useModuleFlag hook"
```

---

### Task 5: Wire Sidebar nav items to module flags

**Files:**
- Modify: `src/components/layout/Sidebar.tsx`

**Step 1: Replace the Sidebar with flag-aware version**

Replace the full contents of `src/components/layout/Sidebar.tsx`:

```typescript
import { NavLink, useParams } from 'react-router-dom'
import {
  LayoutDashboard, Megaphone, FolderOpen, BarChart3, Calendar,
  PenSquare, FileText, Trophy, Search, Gift, Settings,
  HelpCircle, Zap, Inbox, Home, UserCheck, CreditCard, Share2,
} from 'lucide-react'
import { cn } from '@/lib/utils'
import { WorkspaceSwitcher } from './WorkspaceSwitcher'
import { useModuleFlag } from '@/hooks/usePlanFeatures'

interface NavItem {
  label: string
  icon: React.ComponentType<{ className?: string }>
  path: string
  flag?: string
}

const navItems: NavItem[] = [
  { label: 'Home',          icon: Home,            path: 'home' },
  { label: 'Dashboard',     icon: LayoutDashboard, path: 'dashboard' },
  { label: 'Campaigns',     icon: Megaphone,       path: 'campaigns' },
  { label: 'Compose',       icon: PenSquare,       path: 'compose' },
  { label: 'Drafts',        icon: FileText,        path: 'drafts' },
  { label: 'Calendar',      icon: Calendar,        path: 'calendar' },
  { label: 'Library',       icon: FolderOpen,      path: 'library' },
  { label: 'Analytics',     icon: BarChart3,       path: 'analytics',     flag: 'analytics' },
  { label: 'Amplification', icon: Zap,             path: 'amplification', flag: 'amplify' },
  { label: 'Leaderboard',   icon: Trophy,          path: 'leaderboard',   flag: 'leaderboard' },
  { label: 'Prospecting',   icon: Search,          path: 'prospecting',   flag: 'prospecting' },
  { label: 'Inbox',         icon: Inbox,           path: 'inbox',         flag: 'social_inbox' },
  { label: 'Incentives',    icon: Gift,            path: 'incentives',    flag: 'incentives' },
  { label: 'Influencer',    icon: UserCheck,       path: 'influencer',    flag: 'influencers' },
  { label: 'Referrals',     icon: Share2,          path: 'referrals',     flag: 'referrals' },
]

const bottomItems: NavItem[] = [
  { label: 'Billing',  icon: CreditCard,  path: 'billing' },
  { label: 'Settings', icon: Settings,    path: 'settings' },
  { label: 'Help',     icon: HelpCircle,  path: 'help' },
]

function NavItemLink({ item, basePath }: { item: NavItem; basePath: string }) {
  const enabled = useModuleFlag(item.flag ?? '__always_enabled__')
  if (!enabled) return null

  return (
    <li>
      <NavLink
        to={`${basePath}/${item.path}`}
        className={({ isActive }) =>
          cn(
            'flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
            isActive
              ? 'bg-sidebar-active text-white'
              : 'text-sidebar-foreground hover:bg-sidebar-muted/20 hover:text-white'
          )
        }
      >
        <item.icon className="h-5 w-5" />
        {item.label}
      </NavLink>
    </li>
  )
}

export function Sidebar() {
  const { workspaceSlug } = useParams<{ workspaceSlug: string }>()
  const basePath = `/app/${workspaceSlug}`

  return (
    <aside className="flex h-screen w-64 flex-col bg-sidebar text-sidebar-foreground">
      {/* Logo */}
      <div className="flex h-16 items-center px-6">
        <span className="text-xl font-bold text-white">olli.social</span>
      </div>

      {/* Workspace Switcher */}
      <div className="px-3 pb-2">
        <WorkspaceSwitcher />
      </div>

      {/* Navigation */}
      <nav className="flex-1 overflow-y-auto px-3 py-2">
        <ul className="space-y-1">
          {navItems.map((item) => (
            <NavItemLink key={item.path} item={item} basePath={basePath} />
          ))}
        </ul>
      </nav>

      {/* Bottom nav */}
      <div className="border-t border-white/10 px-3 py-2">
        <ul className="space-y-1">
          {bottomItems.map((item) => (
            <NavItemLink key={item.path} item={item} basePath={basePath} />
          ))}
        </ul>
      </div>
    </aside>
  )
}
```

**Step 2: Commit**

```bash
git add src/components/layout/Sidebar.tsx
git commit -m "feat: wire sidebar nav items to module flags"
```

---

### Task 6: Add FlaggedRoute wrapper for direct URL protection

**Files:**
- Create: `src/components/auth/FlaggedRoute.tsx`
- Modify: `src/App.tsx`

**Step 1: Create `FlaggedRoute.tsx`**

```typescript
import { Navigate } from 'react-router-dom'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { useParams } from 'react-router-dom'

interface FlaggedRouteProps {
  flag: string
  children: React.ReactNode
}

export function FlaggedRoute({ flag, children }: FlaggedRouteProps) {
  const { workspaceSlug } = useParams<{ workspaceSlug: string }>()
  const enabled = useModuleFlag(flag)

  if (!enabled) {
    return <Navigate to={`/app/${workspaceSlug}/dashboard`} replace />
  }

  return <>{children}</>
}
```

**Step 2: Wrap flagged routes in `App.tsx`**

In `src/App.tsx`, add the import:
```typescript
import { FlaggedRoute } from '@/components/auth/FlaggedRoute'
```

Then wrap each flagged route inside the workspace `<Route>` block. Replace the 8 flagged routes:

```typescript
<Route path="analytics" element={
  <FlaggedRoute flag="analytics"><AppSuspense><AnalyticsPage /></AppSuspense></FlaggedRoute>
} />
<Route path="amplification" element={
  <FlaggedRoute flag="amplify"><AppSuspense><AmplificationPage /></AppSuspense></FlaggedRoute>
} />
<Route path="leaderboard" element={
  <FlaggedRoute flag="leaderboard"><AppSuspense><LeaderboardPage /></AppSuspense></FlaggedRoute>
} />
<Route path="prospecting" element={
  <FlaggedRoute flag="prospecting"><AppSuspense><ProspectingPage /></AppSuspense></FlaggedRoute>
} />
<Route path="inbox" element={
  <FlaggedRoute flag="social_inbox"><AppSuspense><InboxPage /></AppSuspense></FlaggedRoute>
} />
<Route path="incentives" element={
  <FlaggedRoute flag="incentives"><AppSuspense><IncentivesPage /></AppSuspense></FlaggedRoute>
} />
<Route path="influencer" element={
  <FlaggedRoute flag="influencers"><AppSuspense><InfluencerPage /></AppSuspense></FlaggedRoute>
} />
<Route path="referrals" element={
  <FlaggedRoute flag="referrals"><AppSuspense><ReferralsPage /></AppSuspense></FlaggedRoute>
} />
```

**Step 3: Commit**

```bash
git add src/components/auth/FlaggedRoute.tsx src/App.tsx
git commit -m "feat: add FlaggedRoute to protect disabled module routes"
```

---

### Task 7: Smoke test end-to-end

**Step 1: Disable a flag in Rails console**

```bash
eval "$(rbenv init - zsh)" && bundle exec rails runner "Flipper.disable('analytics')"
```

**Step 2: Reload the app in browser**

Navigate to `http://localhost:3001/app/olli-demo/dashboard` and verify:
- "Analytics" is gone from the sidebar
- Navigating directly to `http://localhost:3001/app/olli-demo/analytics` redirects to dashboard

**Step 3: Re-enable**

```bash
eval "$(rbenv init - zsh)" && bundle exec rails runner "Flipper.enable('analytics')"
```

Reload — Analytics reappears in the sidebar.

**Step 4: Final commit (if any cleanup needed)**

```bash
git add -A
git commit -m "feat: module feature flags gate sidebar nav and routes"
```
