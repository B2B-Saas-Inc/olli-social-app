import { useShortLinks } from '@/hooks/useShortLinks'
import { COMPOSER_PLATFORMS } from '@/lib/composer'
import { findLinks, linkPlan, previewAccount, shortenedText, type ShortLinkSettings } from '@/lib/shortLinks'
import type { Draft, SocialAccount, SocialPlatform } from '@/types'

/** A draft's text as it will go out: its links as the short links the post will use, each openable. */
export function DraftText({ workspaceId, draft, text, settings, accounts }: {
  workspaceId: string
  draft: Draft
  text: string
  settings: ShortLinkSettings | null
  accounts: SocialAccount[]
}) {
  const working = accounts.filter((account) => !account.needs_reconnect && account.destination !== false)
  const platform = (draft.platform as SocialPlatform | null)
    ?? COMPOSER_PLATFORMS.find((p) => working.some((account) => account.platform === p))
    ?? 'linkedin'
  const links = draft.link_settings ? { ...draft.link_settings, skip: draft.link_settings.skip ?? [] } : undefined
  const short = useShortLinks(workspaceId, settings, findLinks(text).map((link) => link.url), {
    platform,
    campaign_id: draft.campaign_id ?? undefined,
    social_account_id: previewAccount(working, platform)?.id,
  }, links)

  // Until the settings load there is no telling which links are shortened.
  const shown = settings ? shortenedText(text, linkPlan(settings, links), short) : text
  const made = new Set(Object.values(short))
  const parts = shown.split(/(https?:\/\/[^\s<>"]+)/)

  return (
    <>
      {parts.map((part, index) => made.has(part)
        ? <a key={index} href={part} target="_blank" rel="noreferrer" className="text-text-link underline">{part}</a>
        : part)}
    </>
  )
}
