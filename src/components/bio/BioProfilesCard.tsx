import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Loader2, Plus } from 'lucide-react'
import toast from 'react-hot-toast'
import { bioPagesApi } from '@/api/bioPages'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Checkbox } from '@/components/ui/checkbox'
import { Input } from '@/components/ui/input'
import { useBioProfiles } from '@/hooks/useBioPage'
import { useQueryClient } from '@tanstack/react-query'
import { BIO_NETWORKS, profileOnPage, type BioPage, type BioProfile } from '@/lib/bioPages'
import { apiErrorMessage } from '@/utils/apiError'
import { BioIcon } from './BioIcon'

interface BioProfilesCardProps {
  workspaceId: string
  page: BioPage
  canEdit: boolean
}

/**
 * The member's connected accounts, ready to put on the page as profile icons.
 * Every profile that isn't on the page yet starts ticked, with its address filled
 * in; the ones Olli can't work out an address for ask for it.
 */
export function BioProfilesCard({ workspaceId, page, canEdit }: BioProfilesCardProps) {
  const profiles = useBioProfiles(workspaceId, true)
  const queryClient = useQueryClient()
  const [unticked, setUnticked] = useState<Set<string>>(new Set())
  const [typed, setTyped] = useState<Record<string, string>>({})
  const [adding, setAdding] = useState(false)

  if (profiles.isLoading || profiles.isError) return null
  const list = profiles.data ?? []

  if (list.length === 0) {
    return canEdit ? (
      <p className="rounded-lg border border-dashed border-border p-3 text-sm text-muted-foreground">
        Connect your social accounts and they appear here, ready to add as profile icons.{' '}
        <Link to="/settings?tab=integrations" className="text-primary underline">Connect an account</Link>
      </p>
    ) : null
  }

  const addressOf = (profile: BioProfile) => (profile.url ?? typed[profile.id] ?? '').trim()
  const onPage = (profile: BioProfile) => profileOnPage(page.items, { network: profile.network, url: profile.url ?? (typed[profile.id] || null) })
  const chosen = list.filter((profile) => canEdit && !onPage(profile) && !unticked.has(profile.id) && addressOf(profile) !== '')
  const atLimit = page.limits.max_links !== null
  const room = atLimit ? Math.max(0, (page.limits.max_links ?? 0) - page.items.filter((item) => item.kind !== 'header').length) : Infinity

  const toggle = (id: string, on: boolean) =>
    setUnticked((previous) => {
      const next = new Set(previous)
      if (on) next.delete(id)
      else next.add(id)
      return next
    })

  const addChosen = async () => {
    setAdding(true)
    try {
      let latest: BioPage | null = null
      for (const profile of chosen.slice(0, room)) {
        latest = await bioPagesApi.addItem(workspaceId, { kind: 'social', network: profile.network, url: addressOf(profile) })
      }
      if (latest) {
        const saved = latest
        queryClient.setQueryData<{ data: BioPage | null }>(['bio-page', workspaceId], (old) => (old ? { ...old, data: saved } : old))
        toast.success(chosen.length === 1 ? 'Added to your page.' : `${chosen.length} profiles added to your page.`)
      }
      if (chosen.length > room) toast.error(`Your page is at its limit of ${page.limits.max_links} links, so the rest were left out.`)
    } catch (error) {
      toast.error(apiErrorMessage(error, 'Some profiles were not added.'))
      queryClient.invalidateQueries({ queryKey: ['bio-page', workspaceId] })
    } finally {
      setAdding(false)
    }
  }

  return (
    <Card>
      <CardHeader className="pb-3">
        <CardTitle className="text-base">Your connected accounts</CardTitle>
        <CardDescription>Tick the profiles to show as icons on your page. Addresses are filled in from the accounts you connected.</CardDescription>
      </CardHeader>
      <CardContent className="space-y-3">
        <ul className="divide-y divide-border" aria-label="Connected accounts">
          {list.map((profile) => {
            const added = onPage(profile)
            const needsAddress = !profile.url && !added
            const ticked = added || (canEdit && !unticked.has(profile.id) && addressOf(profile) !== '')
            const labelId = `profile-${profile.id}`
            return (
              <li key={profile.id} className="flex flex-wrap items-center gap-3 py-2">
                <Checkbox
                  checked={ticked}
                  disabled={added || !canEdit || (needsAddress && addressOf(profile) === '')}
                  aria-labelledby={labelId}
                  onCheckedChange={(on) => toggle(profile.id, on === true)}
                />
                <span className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-muted text-foreground" aria-hidden>
                  <BioIcon network={profile.network} size={16} />
                </span>
                <span className="min-w-0 flex-1">
                  <span id={labelId} className="block truncate text-sm font-medium">{profile.name}</span>
                  <span className="block truncate text-xs text-muted-foreground">
                    {BIO_NETWORKS[profile.network] ?? profile.network}
                    {profile.handle ? ` · @${profile.handle.replace(/^@/, '')}` : ''}
                    {profile.account_type === 'organization' ? ' · Company page' : ''}
                  </span>
                </span>
                {added && <Badge variant="secondary">On your page</Badge>}
                {needsAddress && canEdit && (
                  <Input
                    value={typed[profile.id] ?? ''}
                    onChange={(e) => setTyped((previous) => ({ ...previous, [profile.id]: e.target.value }))}
                    placeholder="Paste the profile address"
                    aria-label={`Address of ${profile.name} on ${BIO_NETWORKS[profile.network] ?? profile.network}`}
                    inputMode="url"
                    className="h-8 w-full text-xs sm:w-56"
                  />
                )}
              </li>
            )
          })}
        </ul>
        {canEdit && (
          <div className="flex items-center justify-between gap-3">
            <p className="text-xs text-muted-foreground" aria-live="polite">
              {chosen.length > 0
                ? `${chosen.length} to add`
                : list.every(onPage)
                  ? 'Everything here is already on your page.'
                  : 'Paste an address to add the rest.'}
            </p>
            <Button type="button" size="sm" disabled={chosen.length === 0 || adding || room === 0} onClick={addChosen}>
              {adding ? <Loader2 className="mr-1.5 h-4 w-4 animate-spin" /> : <Plus className="mr-1.5 h-4 w-4" />}
              Add to my page
            </Button>
          </div>
        )}
      </CardContent>
    </Card>
  )
}
