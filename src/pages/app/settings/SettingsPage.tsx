import { useState, useEffect } from 'react'
import { useSearchParams } from 'react-router-dom'
import { User, Bell, CreditCard, Users, Link2, Building2, Package, Target, Rss, Scissors, Palette, BookOpen } from 'lucide-react'
import { PageHeader } from '@/components/shared/PageHeader'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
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

const TABS: { value: string; label: string; icon: typeof User; flag?: string }[] = [
  { value: 'profile', label: 'Profile', icon: User },
  { value: 'company', label: 'Company', icon: Building2 },
  { value: 'brand', label: 'Brand', icon: Palette },
  { value: 'olli-knows', label: 'What Olli knows', icon: BookOpen, flag: 'ai-agents' },
  { value: 'team', label: 'Team', icon: Users },
  { value: 'products', label: 'Products', icon: Package },
  { value: 'integrations', label: 'Integrations', icon: Link2 },
  { value: 'rss-feeds', label: 'RSS Feeds', icon: Rss },
  { value: 'links', label: 'Links', icon: Scissors },
  { value: 'notifications', label: 'Notifications', icon: Bell },
  { value: 'targeting', label: 'Targeting', icon: Target },
  { value: 'billing', label: 'Billing', icon: CreditCard },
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
  const flagged = TABS.filter((t) => !t.flag || agentsOn)
  const tabs = isBlocked ? flagged.filter((t) => TABS_OPEN_WHEN_BLOCKED.includes(t.value)) : flagged
  const shownTab = tabs.some((t) => t.value === tab) || !isBlocked ? tab : 'profile'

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

      <Tabs value={shownTab} onValueChange={handleTabChange}>
        <TabsList>
          {tabs.map((t) => {
            const Icon = t.icon
            return (
              <TabsTrigger key={t.value} value={t.value} className="gap-2">
                <Icon className="h-4 w-4" />
                {t.label}
              </TabsTrigger>
            )
          })}
        </TabsList>

        <TabsContent value="profile" className="mt-6">
          <ProfileTab />
        </TabsContent>
        <TabsContent value="company" className="mt-6">
          <CompanyTab />
        </TabsContent>
        <TabsContent value="brand" className="mt-6">
          <BrandTab />
        </TabsContent>
        {agentsOn && (
          <TabsContent value="olli-knows" className="mt-6">
            <AgentContextTab />
          </TabsContent>
        )}
        <TabsContent value="team" className="mt-6">
          <TeamTab />
        </TabsContent>
        <TabsContent value="products" className="mt-6">
          <ProductsTab />
        </TabsContent>
        <TabsContent value="integrations" className="mt-6">
          <div className="space-y-4">
            <IntegrationsTab />
            <ExtensionTokenCard />
          </div>
        </TabsContent>
        <TabsContent value="notifications" className="mt-6">
          <NotificationPreferencesTab />
        </TabsContent>
        <TabsContent value="rss-feeds" className="mt-6">
          <RssFeedsTab />
        </TabsContent>
        <TabsContent value="links" className="mt-6">
          <LinksTab />
        </TabsContent>
        <TabsContent value="targeting" className="mt-6">
          <TargetingTab />
        </TabsContent>
        <TabsContent value="billing" className="mt-6">
          <BillingTab />
        </TabsContent>
      </Tabs>
    </div>
  )
}
