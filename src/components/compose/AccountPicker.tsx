import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import type { UseQueryResult } from '@tanstack/react-query'
import { ChevronDown } from 'lucide-react'
import type { SocialAccountsResponse } from '@/api/socialAccounts'
import { AccountBadge } from '@/components/social/NetworkLogo'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { resolvePost, type ComposerState } from '@/lib/composer'
import { renderMentions } from '@/lib/mentions'
import { PLATFORM_NAMES, PLATFORM_TEXT_LIMITS, accountKind } from '@/lib/social'
import { cn } from '@/lib/utils'
import { mediaNeed, textFit } from '@/utils/composeFit'
import { BILLING_PATH } from '@/utils/subscription'
import type { SocialAccount, SocialPlatform } from '@/types'

/** An account that can't be posted to now: its connection broke, or the plan leaves X out. */
export const unusableAccount = (account: SocialAccount, xLocked: boolean) =>
  account.needs_reconnect || (xLocked && account.platform === 'twitter')

interface Props {
  state: ComposerState
  accountsQuery: UseQueryResult<SocialAccountsResponse>
  selected: string[]
  onChange: (ids: string[]) => void
  /** The plan leaves X out: X accounts show but cannot be chosen. */
  xLocked?: boolean
  /** An open slot picked on the Calendar (spec 8.2): its window's networks are chosen. */
  slot?: { at: string; networks: string[] } | null
  /** "company" from a next action (spec 9.3): the organization accounts are chosen. */
  preselect?: 'company' | null
}

/**
 * Compose's "Publish to": a dropdown of accounts by network, each network with how well
 * the post fits it (spec 5.3). What is chosen here decides the editor's network tabs
 * (owner feedback, 2026-12-17).
 */
export function AccountPicker({ state, accountsQuery: query, selected, onChange, xLocked = false, slot = null, preselect = null }: Props) {
  const accounts = query.data?.accounts ?? []
  const unusable = (account: SocialAccount) => unusableAccount(account, xLocked)
  const eligible = accounts.filter((account) => !unusable(account))
  const chosen = eligible.filter((account) => selected.includes(account.id))

  // A slot from the Calendar picks the accounts on its window's networks, once they load.
  const [slotApplied, setSlotApplied] = useState(false)
  useEffect(() => {
    if (!slot || slotApplied || !query.data) return
    onChange(eligible.filter((a) => slot.networks.includes(a.platform)).map((a) => a.id))
    setSlotApplied(true)
  }, [slot, slotApplied, query.data]) // eslint-disable-line react-hooks/exhaustive-deps
  // "Write a company post" picks the company pages, once they load.
  const [preselectApplied, setPreselectApplied] = useState(false)
  useEffect(() => {
    if (preselect !== 'company' || slot || preselectApplied || !query.data) return
    onChange(eligible.filter((a) => a.account_type === 'organization').map((a) => a.id))
    setPreselectApplied(true)
  }, [preselect, slot, preselectApplied, query.data]) // eslint-disable-line react-hooks/exhaustive-deps

  const toggle = (id: string, on: boolean) => onChange(on ? [...selected, id] : selected.filter((x) => x !== id))
  const networks = [...new Set(accounts.map((a) => a.platform))] as SocialPlatform[]
  const fitFor = (platform: SocialPlatform) => {
    const { posts, files } = resolvePost(state, platform)
    const limit = query.data?.textLimits?.[platform] ?? PLATFORM_TEXT_LIMITS[platform]
    return { need: mediaNeed(platform, files.length), ...textFit(platform, posts.map((post) => renderMentions(platform, post)), limit) }
  }
  const needed = (query.data?.companyPagesNeeded ?? []).map((platform) => PLATFORM_NAMES[platform])
  const linkClass = 'text-text-link underline'
  const chosenNetworks = [...new Set(chosen.map((a) => PLATFORM_NAMES[a.platform] ?? a.platform))]

  let body
  if (query.isLoading) {
    body = <p className="text-sm text-text-tertiary">Loading accounts…</p>
  } else if (query.isError) {
    body = (
      <div className="flex items-center gap-3">
        <p className="text-sm text-status-negative-text">Your accounts did not load.</p>
        <Button variant="outline" size="sm" onClick={() => query.refetch()}>Retry</Button>
      </div>
    )
  } else if (accounts.length === 0 && needed.length === 0) {
    body = (
      <p className="text-sm text-text-secondary">
        No accounts connected yet.{' '}
        <Link to="/settings?tab=integrations" className={linkClass}>Connect one in Settings.</Link>
      </p>
    )
  } else {
    body = (
      <Popover>
        <PopoverTrigger asChild>
          <Button type="button" variant="outline" className="h-auto min-h-10 w-full justify-between gap-3 py-2 text-left font-normal" aria-describedby="publish-to-label">
            <span className={cn('min-w-0 truncate', chosen.length === 0 && 'text-text-secondary')}>
              {chosen.length === 0
                ? 'Choose accounts'
                : chosen.length === 1
                  ? `${chosen[0]!.name} · ${chosenNetworks[0]}`
                  : `${chosen.length} accounts · ${chosenNetworks.join(', ')}`}
            </span>
            <ChevronDown className="h-4 w-4 shrink-0 text-text-secondary" aria-hidden />
          </Button>
        </PopoverTrigger>
        <PopoverContent align="start" className="max-h-[min(32rem,70vh)] w-[var(--radix-popover-trigger-width)] min-w-[18rem] overflow-y-auto p-0">
          <div className="sticky top-0 z-10 flex items-center justify-end gap-1 border-b border-border-subtle bg-surface-raised px-2 py-1">
            <Button type="button" variant="ghost" size="sm" className="text-text-link" disabled={eligible.length === 0 || chosen.length === eligible.length}
              onClick={() => onChange(eligible.map((account) => account.id))}>Select all</Button>
            <Button type="button" variant="ghost" size="sm" className="text-text-link" disabled={!chosen.length}
              onClick={() => onChange([])}>Select none</Button>
          </div>
          <div className="divide-y divide-border-subtle px-4">
            {networks.map((platform) => {
              const fit = fitFor(platform)
              const name = PLATFORM_NAMES[platform] ?? platform
              return (
                <fieldset key={platform} className="py-3">
                  <legend className="sr-only">{name}</legend>
                  <div className="flex items-baseline justify-between gap-3 text-sm" aria-hidden>
                    <span className="font-semibold text-text-primary">{name}</span>
                    {fit.need
                      ? <span className="text-status-warning-text">{fit.need}</span>
                      : <span className={fit.over ? 'font-medium text-status-negative-text' : 'text-text-secondary'}>{fit.label}</span>}
                  </div>
                  <p className="sr-only">
                    {fit.need ? `${name}: ${fit.need.toLowerCase()}.` : `${name}: ${fit.label} characters${fit.over ? ', too long' : ''}.`}
                  </p>
                  {!fit.need && (
                    <div className="mt-1.5 h-1 rounded-full bg-surface-muted" aria-hidden>
                      <div className={cn('h-full rounded-full', fit.over ? 'bg-status-negative-fill' : 'bg-fill-brand')} style={{ width: `${Math.round(fit.ratio * 100)}%` }} />
                    </div>
                  )}
                  <ul className="mt-2">
                    {accounts.filter((a) => a.platform === platform).map((account) => (
                      <li key={account.id}>
                        <label className={cn('flex min-h-9 items-center gap-3 py-1 text-sm', unusable(account) ? 'opacity-60' : 'cursor-pointer')}>
                          <Checkbox
                            disabled={unusable(account)}
                            checked={!unusable(account) && selected.includes(account.id)}
                            onCheckedChange={(on) => toggle(account.id, on === true)}
                          />
                          <AccountBadge platform={account.platform} name={account.name} avatarUrl={account.avatar_url} />
                          <span className="min-w-0 flex-1 truncate text-text-primary">{account.name}</span>
                          <span className="shrink-0 text-text-secondary">
                            {account.needs_reconnect ? 'Reconnect needed' : xLocked && account.platform === 'twitter' ? 'Team plan' : accountKind(account)}
                          </span>
                        </label>
                      </li>
                    ))}
                  </ul>
                </fieldset>
              )
            })}
          </div>
          <Notices accounts={accounts} needed={needed} xLocked={xLocked} />
        </PopoverContent>
      </Popover>
    )
  }

  return (
    <section aria-labelledby="publish-to-label" className="space-y-1.5">
      <h2 id="publish-to-label" className="text-sm font-semibold text-text-primary">Publish to</h2>
      {body}
    </section>
  )
}

function Notices({ accounts, needed, xLocked }: { accounts: SocialAccount[]; needed: string[]; xLocked: boolean }) {
  const linkClass = 'text-text-link underline'
  const notes = [
    needed.length > 0 && (
      <p key="company">
        No {needed.join(' or ')} company page is chosen for this workspace.{' '}
        <Link to="/settings?tab=integrations" className={linkClass}>Choose one in Settings.</Link>
      </p>
    ),
    xLocked && accounts.some((a) => a.platform === 'twitter') && (
      <p key="x">
        Posting to X is part of the Team plan. <Link to={BILLING_PATH} className={linkClass}>Upgrade to post to X.</Link>
      </p>
    ),
    accounts.some((a) => a.needs_reconnect) && (
      <p key="reconnect">
        Some accounts need to be reconnected before you can post to them.{' '}
        <Link to="/settings?tab=integrations" className={linkClass}>Reconnect in Settings.</Link>
      </p>
    ),
  ].filter(Boolean)
  if (notes.length === 0) return null
  return <div className="space-y-2 border-t border-border-subtle px-4 py-3 text-sm text-text-secondary">{notes}</div>
}
