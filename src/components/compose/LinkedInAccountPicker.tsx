import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import type { Integration } from '@/types'

export interface LinkedInAccount {
  integrationId: string
  authorType: 'personal' | 'organization'
  label: string
}

interface Props {
  integration: Integration | null
  value: LinkedInAccount | null
  onChange: (account: LinkedInAccount) => void
}

export function buildLinkedInAccounts(integration: Integration | null): LinkedInAccount[] {
  if (!integration || integration.status !== 'active') return []

  const accounts: LinkedInAccount[] = []
  const settings = integration.platform_user as Record<string, string> | undefined

  if (settings?.display_name) {
    accounts.push({
      integrationId: integration.id,
      authorType: 'personal',
      label: `${settings.display_name} (Personal)`,
    })
  }

  if (settings?.selected_organization_name) {
    accounts.push({
      integrationId: integration.id,
      authorType: 'organization',
      label: `${settings.selected_organization_name} (Organization)`,
    })
  }

  return accounts
}

export function LinkedInAccountPicker({ integration, value, onChange }: Props) {
  const accounts = buildLinkedInAccounts(integration)

  if (accounts.length === 0) {
    return (
      <p className="text-sm text-muted-foreground">
        No active LinkedIn account connected.{' '}
        <a href="../settings?tab=integrations" className="underline text-primary">
          Connect one in Settings.
        </a>
      </p>
    )
  }

  const selectedKey = value ? `${value.integrationId}:${value.authorType}` : ''

  return (
    <Select
      value={selectedKey}
      onValueChange={(key) => {
        const account = accounts.find((a) => `${a.integrationId}:${a.authorType}` === key)
        if (account) onChange(account)
      }}
    >
      <SelectTrigger>
        <SelectValue placeholder="Select LinkedIn account" />
      </SelectTrigger>
      <SelectContent>
        {accounts.map((account) => (
          <SelectItem
            key={`${account.integrationId}:${account.authorType}`}
            value={`${account.integrationId}:${account.authorType}`}
          >
            {account.label}
          </SelectItem>
        ))}
      </SelectContent>
    </Select>
  )
}
