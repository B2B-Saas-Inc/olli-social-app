import { useState, useEffect } from 'react'
import { useSearchParams } from 'react-router-dom'
import { User, Bell, CreditCard, Users, Link2, Building2, Package, Target, Rss, Scissors, Palette, BookOpen } from 'lucide-react'
import { PageHeader } from '@/components/shared/PageHeader'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Select, SelectContent, SelectGroup, SelectItem, SelectLabel, SelectTrigger, SelectValue } from '@/components/ui/select'
import { NotificationPreferencesTab } from './NotificationPreferencesTab'
import { CompanyTab } from './CompanyTab'
import { BrandTab } from './BrandTab'
import { IntegrationsTab } from './IntegrationsTab'
import { BillingTab } from './BillingTab'
import { TeamTab } from './TeamTab'
import { ProductsTab } from './ProductsTab'
import { ProfileTab } from './ProfileTab'
import { TargetingTab } from './TargetingTab'
import { RssFeedsTab } from './RssFeedsTab'
import { LinksTab } from './LinksTab'
import { AgentContextTab } from './AgentContextTab'
import { ExtensionTokenCard } from '@/components/settings/ExtensionTokenCard'
import { useIsSubscriptionBlocked } from '@/hooks/useSubscriptionBlock'
import { useModuleFlag } from '@/hooks/usePlanFeatures'

type SettingsTab = { value: string; label: string; icon: typeof User; flag?: string }

// Twelve sections do not fit one row, so they are grouped: a list beside the
// content where the page is wide enough, a select above it where it is not
// (.olli-sections in shell.css).
const GROUPS: { label: string; tabs: SettingsTab[] }[] = [
  {
    label: 'Account',
    tabs: [
      { value: 'profile', label: 'Profile', icon: User },
      { value: 'notifications', label: 'Notifications', icon: Bell },
    ],
  },
  {
    label: 'Workspace',
    tabs: [
      { value: 'company', label: 'Company', icon: Building2 },
      { value: 'team', label: 'Team', icon: Users },
      { value: 'billing', label: 'Billing', icon: CreditCard },
    ],
  },
  {
    label: 'Brand and audience',
    tabs: [
      { value: 'brand', label: 'Brand', icon: Palette },
      { value: 'olli-knows', label: 'What Olli knows', icon: BookOpen, flag: 'ai-agents' },
      { value: 'products', label: 'Products', icon: Package },
      { value: 'targeting', label: 'Targeting', icon: Target },
    ],
  },
  {
    label: 'Connections',
    tabs: [
      { value: 'integrations', label: 'Integrations', icon: Link2 },
      { value: 'rss-feeds', label: 'RSS Feeds', icon: Rss },
      { value: 'links', label: 'Links', icon: Scissors },
    ],
  },
]

// The other tabs load data the API refuses for a lapsed workspace.
const TABS_OPEN_WHEN_BLOCKED = ['profile', 'billing']

export default function SettingsPage() {
  const [searchParams, setSearchParams] = useSearchParams()
  const initialTab = searchParams.get('tab') || 'profile'
  const [tab, setTab] = useState(initialTab)

  useEffect(() => {
    const paramTab = searchParams.get('tab')
    if (paramTab && paramTab !== tab) {
      setTab(paramTab)
    }
  }, [searchParams, tab])

  const isBlocked = useIsSubscriptionBlocked()
  const agentsOn = useModuleFlag('ai-agents')
  const groups = GROUPS.map((group) => ({
    ...group,
    tabs: group.tabs.filter(
      (t) => (!t.flag || agentsOn) && (!isBlocked || TABS_OPEN_WHEN_BLOCKED.includes(t.value)),
    ),
  })).filter((group) => group.tabs.length > 0)
  // A link to a section this workspace cannot open lands on the first one it can.
  const shownTab = groups.some((group) => group.tabs.some((t) => t.value === tab)) ? tab : groups[0].tabs[0].value

  const handleTabChange = (value: string) => {
    setTab(value)
    setSearchParams({ tab: value })
  }

  return (
    <div className="space-y-6">
      <PageHeader
        title="Settings"
        description="Manage your account and workspace settings"
      />

      <Tabs
        value={shownTab}
        onValueChange={handleTabChange}
        orientation="vertical"
        className="olli-sections"
      >
        <div className="olli-sections-body">
          <Select value={shownTab} onValueChange={handleTabChange}>
            <SelectTrigger aria-label="Settings section" className="olli-sections-select h-11">
              <SelectValue />
            </SelectTrigger>
            <SelectContent>
              {groups.map((group) => (
                <SelectGroup key={group.label}>
                  <SelectLabel>{group.label}</SelectLabel>
                  {group.tabs.map((t) => (
                    <SelectItem key={t.value} value={t.value}>{t.label}</SelectItem>
                  ))}
                </SelectGroup>
              ))}
            </SelectContent>
          </Select>

          <TabsList
            aria-label="Settings sections"
            className="olli-sections-list h-auto flex-col items-stretch justify-start gap-5 bg-transparent p-0"
          >
            {groups.map((group) => (
              <div key={group.label} role="presentation" className="flex flex-col gap-0.5">
                <p aria-hidden className="px-2 pb-1 text-xs font-medium text-text-tertiary">{group.label}</p>
                {group.tabs.map((t) => {
                  const Icon = t.icon
                  return (
                    <TabsTrigger
                      key={t.value}
                      value={t.value}
                      className="group min-h-[34px] justify-start gap-2.5 rounded-lg px-2 text-text-secondary hover:bg-fill-ghost-neutral-hover hover:text-text-primary data-[state=active]:bg-fill-selected data-[state=active]:font-semibold data-[state=active]:text-text-primary data-[state=active]:shadow-none"
                    >
                      <Icon aria-hidden className="h-4 w-4 shrink-0 text-icon-secondary group-data-[state=active]:text-icon-link" />
                      {t.label}
                    </TabsTrigger>
                  )
                })}
              </div>
            ))}
          </TabsList>

          <div className="min-w-0">
          <TabsContent value="profile" className="mt-0">
            <ProfileTab />
          </TabsContent>
          <TabsContent value="company" className="mt-0">
            <CompanyTab />
          </TabsContent>
          <TabsContent value="brand" className="mt-0">
            <BrandTab />
          </TabsContent>
          {agentsOn && (
            <TabsContent value="olli-knows" className="mt-0">
              <AgentContextTab />
            </TabsContent>
          )}
          <TabsContent value="team" className="mt-0">
            <TeamTab />
          </TabsContent>
          <TabsContent value="products" className="mt-0">
            <ProductsTab />
          </TabsContent>
          <TabsContent value="integrations" className="mt-0">
            <div className="space-y-4">
              <IntegrationsTab />
              <ExtensionTokenCard />
            </div>
          </TabsContent>
          <TabsContent value="notifications" className="mt-0">
            <NotificationPreferencesTab />
          </TabsContent>
          <TabsContent value="rss-feeds" className="mt-0">
            <RssFeedsTab />
          </TabsContent>
          <TabsContent value="links" className="mt-0">
            <LinksTab />
          </TabsContent>
          <TabsContent value="targeting" className="mt-0">
            <TargetingTab />
          </TabsContent>
          <TabsContent value="billing" className="mt-0">
            <BillingTab />
          </TabsContent>
          </div>
        </div>
      </Tabs>
    </div>
  )
}
