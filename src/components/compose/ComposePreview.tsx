import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { feedApi } from '@/api/feed'
import { NetworkLogo } from '@/components/social/NetworkLogo'
import { PostPreview, type PostPreviewData } from '@/components/social/PostPreview'
import { firstUrl } from '@/components/social/previewText'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { resolvePost, signText, type ComposerState } from '@/lib/composer'
import { renderMentions } from '@/lib/mentions'
import { knownShortLinkSettings, linkPlan, shortenedText } from '@/lib/shortLinks'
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
}: {
  workspaceId: string
  state: ComposerState
  tab: 'original' | 'advanced' | SocialPlatform
  platforms: SocialPlatform[]
  accounts: SocialAccount[]
  signoff?: boolean
}) {
  const [picked, setPicked] = useState<SocialPlatform | null>(null)
  const [accountId, setAccountId] = useState<string | null>(null)
  const following = tab !== 'original' && tab !== 'advanced'
  const platform: SocialPlatform | null = following ? tab : picked && platforms.includes(picked) ? picked : platforms[0] ?? null

  const own = accounts.filter((a) => a.platform === platform)
  const account = own.find((a) => a.id === accountId) ?? own.find((a) => a.account_type === 'organization') ?? own[0] ?? null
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

  // The text shows short links as they will go out; the link card stays the destination's.
  const plan = linkPlan(knownShortLinkSettings(), state.links)
  const shown = preview
    ? { ...preview, content: shortenedText(preview.content, plan), thread_replies: preview.thread_replies?.map((reply) => shortenedText(reply, plan)) }
    : preview
  const shortened = !!shown && shown.content !== preview?.content

  if (!platform || !shown) {
    return (
      <section aria-labelledby="compose-preview" className="space-y-2">
        <h2 id="compose-preview" className="text-sm font-semibold text-text-primary">Preview</h2>
        <p className="text-sm text-text-secondary">Connect a network to see how the post will look there.</p>
      </section>
    )
  }

  return (
    <section aria-labelledby="compose-preview" className="space-y-3">
      <div className="flex items-center justify-between gap-2">
        <h2 id="compose-preview" className="text-sm font-semibold text-text-primary">Preview on {networkName(platform)}</h2>
        {own.length > 1 && (
          <Select value={account?.id} onValueChange={setAccountId}>
            <SelectTrigger className="h-8 w-auto max-w-[11rem] text-xs" aria-label="Preview as"><SelectValue /></SelectTrigger>
            <SelectContent>
              {own.map((a) => <SelectItem key={a.id} value={a.id}>{a.name}</SelectItem>)}
            </SelectContent>
          </Select>
        )}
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
        preview={{ ...shown, link_preview: url ? { url, title: card.data?.title, description: card.data?.description, image_url: card.data?.image_url, site_name: card.data?.site_name } : null }}
        timeLabel="Now"
      />
      <p className="text-xs text-text-tertiary">
        {following ? 'Shows this tab’s text and media.' : 'Shows the original as this network gets it. Edit a network’s tab to change just that one.'}
        {shortened && ' Short links get their code when the post is sent.'}
      </p>
    </section>
  )
}
