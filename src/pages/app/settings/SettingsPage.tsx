import { useSearchParams } from 'react-router-dom'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { PageHeader } from '@/components/shared/PageHeader'
import { CompanyTab } from './CompanyTab'
import { TeamTab } from './TeamTab'
import { ProductsTab } from './ProductsTab'
import { BillingTab } from './BillingTab'
import { IntegrationsTab } from './IntegrationsTab'
import { TargetingTab } from './TargetingTab'

export default function SettingsPage() {
  const [searchParams] = useSearchParams()
  const defaultTab = searchParams.get('tab') || 'company'

  return (
    <div className="space-y-6">
      <PageHeader title="Settings" description="Manage your workspace settings" />
      <Tabs defaultValue={defaultTab}>
        <TabsList>
          <TabsTrigger value="company">Company</TabsTrigger>
          <TabsTrigger value="team">Team</TabsTrigger>
          <TabsTrigger value="products">Products</TabsTrigger>
          <TabsTrigger value="billing">Billing</TabsTrigger>
          <TabsTrigger value="integrations">Integrations</TabsTrigger>
          <TabsTrigger value="targeting">Targeting</TabsTrigger>
        </TabsList>
        <TabsContent value="company"><CompanyTab /></TabsContent>
        <TabsContent value="team"><TeamTab /></TabsContent>
        <TabsContent value="products"><ProductsTab /></TabsContent>
        <TabsContent value="billing"><BillingTab /></TabsContent>
        <TabsContent value="integrations"><IntegrationsTab /></TabsContent>
        <TabsContent value="targeting"><TargetingTab /></TabsContent>
      </Tabs>
    </div>
  )
}
