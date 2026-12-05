import { useRole } from '@/hooks/useRole'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import type { SocialAccount, SocialPlatform } from '@/types'

interface Props {
  platform: SocialPlatform
  /** Every account on this network the viewer can see here. */
  accounts: SocialAccount[]
  needed: boolean
  disabled: boolean
  onChange: (accountId: string | null) => void
}

const NONE = 'none'

/** Which company page this workspace publishes as on one network. */
export function CompanyPagePicker({ platform, accounts, needed, disabled, onChange }: Props) {
  const { isAdmin } = useRole()
  const label = platform === 'twitter' || platform === 'instagram' ? 'company account' : 'company page'

  // The same page connected by two people is one choice.
  const pages = [
    ...new Map(accounts.filter((a) => a.account_type === 'organization').map((a) => [a.external_id, a])).values(),
  ]
  if (pages.length === 0) return null

  const current = pages.find((page) => page.destination)
  const id = `company-page-${platform}`

  if (!isAdmin) {
    return (
      <p className="text-sm text-muted-foreground">
        {current
          ? `This workspace publishes as ${current.name}.`
          : `None of these is this workspace's ${label}. A workspace admin chooses it.`}
      </p>
    )
  }

  return (
    <div className="space-y-1.5 rounded-md border bg-muted/30 p-3">
      <Label htmlFor={id}>This workspace's {label}</Label>
      <Select
        value={current?.id ?? (needed ? '' : NONE)}
        disabled={disabled}
        onValueChange={(value) => onChange(value === NONE ? null : value)}
      >
        <SelectTrigger id={id} className="w-full max-w-sm bg-background">
          <SelectValue placeholder={`Choose a ${label}`} />
        </SelectTrigger>
        <SelectContent>
          {pages.map((page) => <SelectItem key={page.id} value={page.id}>{page.name}</SelectItem>)}
          <SelectItem value={NONE}>No {label}</SelectItem>
        </SelectContent>
      </Select>
      <p className={needed ? 'text-sm text-destructive' : 'text-sm text-muted-foreground'}>
        {needed
          ? `Choose one before anyone can post as a ${label} here.`
          : 'New posts can go to this one and to personal accounts. Scheduled posts keep their account.'}
      </p>
    </div>
  )
}
