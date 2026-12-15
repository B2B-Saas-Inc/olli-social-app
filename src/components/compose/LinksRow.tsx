import { Link2 } from 'lucide-react'
import { Switch } from '@/components/ui/switch'
import { effectiveUtm, emptyLinkChoice, LONG_REASONS, linkPlan, linksIn, taggedUrl, UTM_COMPANIES, UTM_NETWORKS, type LinkChoice, type ShortLinkSettings } from '@/lib/shortLinks'
import { PLATFORM_NAMES } from '@/lib/social'
import type { SocialPlatform } from '@/types'

interface Props {
  /** A network's version, or null for the original, which shows what most networks do. */
  platform: SocialPlatform | null
  posts: string[]
  settings: ShortLinkSettings | null
  links: LinkChoice | undefined
  onChange: (links: LinkChoice) => void
}

/** The post's links: which become short links, where each goes, and a switch to leave one long. */
export function LinksRow({ platform, posts, settings, links = emptyLinkChoice(), onChange }: Props) {
  if (!settings?.enabled) return null
  const plan = linkPlan(settings, platform ?? 'linkedin', links)
  const found = linksIn(posts, plan)
  if (found.length === 0) return null

  const postOff = links.shorten === false || (links.shorten === undefined && !settings.shorten_by_default)
  const values = platform ? { network: UTM_NETWORKS[platform], network_company: UTM_COMPANIES[platform] } : {}
  const utm = effectiveUtm(settings, links)
  const toggle = (url: string, on: boolean) =>
    onChange({ ...links, skip: on ? links.skip.filter((skipped) => skipped !== url) : [...links.skip, url] })

  return (
    <div className="space-y-1.5 rounded-md border bg-muted/30 p-2.5">
      <p className="flex items-center gap-1.5 text-xs font-medium">
        <Link2 className="h-3.5 w-3.5" aria-hidden="true" />
        {platform === 'instagram'
          ? 'Instagram captions don’t link, so links stay as written.'
          : postOff
            ? 'Shortening is off for this post. Turn it on when you publish.'
            : `Links go out as ${plan.host} short links${platform ? '' : ' on every network except Instagram'}.`}
      </p>
      {platform !== 'instagram' && !postOff && (
        <ul className="space-y-1">
          {found.map(({ url, reason }) => {
            const changeable = reason === null || reason === 'skipped'
            return (
              <li key={url} className="flex items-start gap-2 text-xs">
                <Switch
                  checked={reason === null}
                  disabled={!changeable}
                  onCheckedChange={(on) => toggle(url, on)}
                  aria-label={`Shorten ${url}`}
                  className="mt-0.5 scale-75"
                />
                <span className="min-w-0 flex-1">
                  <span className="block truncate font-mono" title={url}>{url}</span>
                  <span className="block truncate text-muted-foreground" title={reason === null ? taggedUrl(url, utm, values) : undefined}>
                    {reason === null
                      ? `Goes to ${taggedUrl(url, utm, values)}`
                      : LONG_REASONS[reason]}
                  </span>
                </span>
              </li>
            )
          })}
        </ul>
      )}
      {platform && platform !== 'instagram' && !postOff && (
        <p className="text-[11px] text-muted-foreground">
          {PLATFORM_NAMES[platform]} counts each short link at its short length.
        </p>
      )}
    </div>
  )
}
