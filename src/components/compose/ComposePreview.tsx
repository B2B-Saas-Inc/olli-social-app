import { useState } from 'react'
import { useShortLinks } from '@/hooks/useShortLinks'
import { useQuery } from '@tanstack/react-query'
import { feedApi } from '@/api/feed'
import { PanelRightClose } from 'lucide-react'
import { AccountBadge, NetworkLogo } from '@/components/social/NetworkLogo'
import { Button } from '@/components/ui/button'
import { PostPreview, type PostPreviewData } from '@/components/social/PostPreview'
import { firstUrl } from '@/components/social/previewText'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { resolvePost, signText, type ComposerState } from '@/lib/composer'
import { renderMentions } from '@/lib/mentions'
import { knownShortLinkSettings, linkPlan, linksIn, previewAccount, shortenedText, type PreviewContext } from '@/lib/shortLinks'
import { networkName } from '@/lib/social'
import { cn } from '@/lib/utils'
import type { SocialAccount, SocialPlatform } from '@/types'

/** The post as one network will show it, built from what is in the editor now. */
export function previewFor(state: ComposerState, platform: SocialPlatform, account: SocialAccount | null, signoff: boolean): PostPreviewData {
  const { posts, files } = resolvePost(state, platform)
  const [first = '', ...replies] = posts.map((post) => renderMentions(platform, post))
  return {
    platform,
    content: signoff ? signText(first) : first,
    thread_replies: replies,
    account: account
      ? { name: account.name, handle: account.handle, avatar_url: account.avatar_url, account_type: account.account_type, platform: account.platform }
      : null,
    media: files
      .filter((file) => file.url)
      .map((file) => ({
        kind: file.type?.startsWith('video/') ? 'video' : 'image',
        url: file.url as string,
        alt_text: file.alt ?? null,
        width: file.width ?? null,
        height: file.height ?? null,
      })),
  }
}

/**
 * Compose's live preview (owner feedback, 2026-12-11): it follows the network tab being
 * edited. On the original or Advanced tab a row of networks picks which one to show.
 */
export function ComposePreview({
  workspaceId,
  state,
  tab,
  platforms,
  accounts,
  signoff = false,
  linkContext,
  onCollapse,
}: {
  linkContext: PreviewContext
  workspaceId: string
  state: ComposerState
  tab: 'original' | 'advanced' | SocialPlatform
  platforms: SocialPlatform[]
  accounts: SocialAccount[]
  signoff?: boolean
  /** Folds the preview away to the right (owner feedback, 2026-12-17). */
  onCollapse?: () => void
}) {
  const [picked, setPicked] = useState<SocialPlatform | null>(null)
  const [accountId, setAccountId] = useState<string | null>(null)
  const following = tab !== 'original' && tab !== 'advanced'
  const platform: SocialPlatform | null = following ? tab : picked && platforms.includes(picked) ? picked : platforms[0] ?? null

  const own = accounts.filter((a) => a.platform === platform)
  const account = own.find((a) => a.id === accountId) ?? (platform ? previewAccount(accounts, platform) : null)
  const preview = platform ? previewFor(state, platform, account, signoff) : null

  // A link card, as the network draws one, when the post has a link and no media.
  const url = preview && !preview.media.length ? firstUrl(preview.content) : null
  const card = useQuery({
    queryKey: ['compose-link-preview', workspaceId, url],
    queryFn: () => feedApi.preview(workspaceId, url as string),
    enabled: !!url,
    retry: false,
    staleTime: 10 * 60_000,
  })

  // The text shows the short links the post will use; the link card stays the destination's.
  const settings = knownShortLinkSettings()
  const plan = linkPlan(settings, state.links)
  const found = preview ? linksIn([preview.content, ...(preview.thread_replies ?? [])], plan).filter((link) => link.reason === null) : []
  const short = useShortLinks(workspaceId, settings, found.map((link) => link.url), {
    platform: platform ?? 'linkedin',
    campaign_id: linkContext.campaign?.id,
    social_account_id: account?.id,
  }, state.links)
  const shown = preview
    ? { ...preview, content: shortenedText(preview.content, plan, short), thread_replies: preview.thread_replies?.map((reply) => shortenedText(reply, plan, short)) }
    : preview

  const collapse = onCollapse && (
    <Button type="button" variant="ghost" size="sm" className="h-8 w-8 shrink-0 p-0" onClick={onCollapse} aria-label="Hide preview" title="Hide preview">
      <PanelRightClose className="h-4 w-4" aria-hidden />
    </Button>
  )

  if (!platform || !shown) {
    return (
      <section aria-labelledby="compose-preview" className="space-y-2">
        <div className="flex items-center justify-between gap-2">
          <h2 id="compose-preview" className="text-sm font-semibold text-text-primary">Preview</h2>
          {collapse}
        </div>
        <p className="text-sm text-text-secondary">Choose accounts in Publish to and the post shows here as each network will show it.</p>
      </section>
    )
  }

  return (
    <section aria-labelledby="compose-preview" className="space-y-3">
      <div className="flex items-center justify-between gap-2">
        <h2 id="compose-preview" className="mr-auto text-sm font-semibold text-text-primary">Preview on {networkName(platform)}</h2>
        {own.length > 1 && (
          <Select value={account?.id} onValueChange={setAccountId}>
            <SelectTrigger className="h-8 w-auto max-w-[11rem] text-xs" aria-label="Preview as"><SelectValue /></SelectTrigger>
            <SelectContent>
              {own.map((a) => (
                <SelectItem key={a.id} value={a.id}>
                  <span className="flex items-center gap-2"><AccountBadge platform={null} name={a.name} avatarUrl={a.avatar_url} size="xs" />{a.name}</span>
                </SelectItem>
              ))}
            </SelectContent>
          </Select>
        )}
        {collapse}
      </div>
      {!following && platforms.length > 1 && (
        <div role="radiogroup" aria-label="Network to preview" className="flex flex-wrap gap-1.5">
          {platforms.map((p) => (
            <button
              key={p}
              type="button"
              role="radio"
              aria-checked={p === platform}
              aria-label={networkName(p)}
              title={networkName(p)}
              onClick={() => setPicked(p)}
              className={cn(
                'inline-flex h-8 w-8 items-center justify-center rounded-full border',
                p === platform ? 'border-fill-brand bg-fill-selected' : 'border-border-subtle bg-surface-raised hover:bg-fill-ghost-neutral-hover',
              )}
            >
              <NetworkLogo platform={p} className="h-4 w-4" />
            </button>
          ))}
        </div>
      )}
      <PostPreview
        openable={Object.values(short)}
        preview={{ ...shown, link_preview: url ? { url, title: card.data?.title, description: card.data?.description, image_url: card.data?.image_url, site_name: card.data?.site_name } : null }}
        timeLabel="Now"
      />
      <p className="text-xs text-text-tertiary">
        {following ? 'Shows this tab’s text and media.' : 'Shows the original as this network gets it. Edit a network’s tab to change just that one.'}
        {found.length > 0 && ' Short links are the ones this post will use; open one to check it.'}
      </p>
    </section>
  )
}
