import { useState, useEffect } from 'react'
import { useSearchParams } from 'react-router-dom'
import { Settings, User, Bell, CreditCard, Users, Link2 } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { PageHeader } from '@/components/shared/PageHeader'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { NotificationPreferencesTab } from './NotificationPreferencesTab'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Button } from '@/components/ui/button'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { getInitials } from '@/lib/utils'

function ProfileTab() {
  const user = useAuthStore((s) => s.user)

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Profile Information</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="flex items-center gap-4">
            <Avatar className="h-16 w-16">
              <AvatarImage src={user?.photo_url || undefined} />
              <AvatarFallback className="text-lg">
                {getInitials(user?.display_name || user?.email || '?')}
              </AvatarFallback>
            </Avatar>
            <div>
              <p className="font-medium">{user?.display_name || 'No name set'}</p>
              <p className="text-sm text-muted-foreground">{user?.email}</p>
            </div>
          </div>
          <div className="grid gap-4 sm:grid-cols-2">
            <div className="space-y-2">
              <Label>Display Name</Label>
              <Input defaultValue={user?.display_name || ''} placeholder="Your name" />
            </div>
            <div className="space-y-2">
              <Label>Email</Label>
              <Input defaultValue={user?.email || ''} disabled />
            </div>
          </div>
          <div className="flex justify-end">
            <Button>Save Changes</Button>
          </div>
        </CardContent>
      </Card>
    </div>
  )
}

function WorkspaceTab() {
  const { workspace } = useWorkspace()

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Workspace Settings</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="grid gap-4 sm:grid-cols-2">
            <div className="space-y-2">
              <Label>Workspace Name</Label>
              <Input defaultValue={workspace?.name || ''} />
            </div>
            <div className="space-y-2">
              <Label>Slug</Label>
              <Input defaultValue={workspace?.slug || ''} disabled />
            </div>
          </div>
          <div className="space-y-2">
            <Label>Description</Label>
            <Input defaultValue={workspace?.description || ''} placeholder="Describe your workspace" />
          </div>
          <div className="flex justify-end">
            <Button>Save Changes</Button>
          </div>
        </CardContent>
      </Card>
    </div>
  )
}

function IntegrationsTab() {
  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Connected Integrations</CardTitle>
        </CardHeader>
        <CardContent>
          <p className="text-sm text-muted-foreground">
            Manage your connected integrations from the integrations page.
          </p>
        </CardContent>
      </Card>
    </div>
  )
}

function BillingTab() {
  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Billing & Subscription</CardTitle>
        </CardHeader>
        <CardContent>
          <p className="text-sm text-muted-foreground">
            Manage your subscription and billing details.
          </p>
        </CardContent>
      </Card>
    </div>
  )
}

const TABS = [
  { value: 'profile', label: 'Profile', icon: User },
  { value: 'workspace', label: 'Workspace', icon: Settings },
  { value: 'notifications', label: 'Notifications', icon: Bell },
  { value: 'integrations', label: 'Integrations', icon: Link2 },
  { value: 'billing', label: 'Billing', icon: CreditCard },
]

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

      <Tabs value={tab} onValueChange={handleTabChange}>
        <TabsList>
          {TABS.map((t) => {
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
        <TabsContent value="workspace" className="mt-6">
          <WorkspaceTab />
        </TabsContent>
        <TabsContent value="notifications" className="mt-6">
          <NotificationPreferencesTab />
        </TabsContent>
        <TabsContent value="integrations" className="mt-6">
          <IntegrationsTab />
        </TabsContent>
        <TabsContent value="billing" className="mt-6">
          <BillingTab />
        </TabsContent>
      </Tabs>
    </div>
  )
}
