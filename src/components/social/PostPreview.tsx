import { createContext, useContext, useState } from 'react'
import { Bookmark, ChevronLeft, ChevronRight, Heart, MessageCircle, Repeat2, Send, Share, ThumbsUp } from 'lucide-react'
import { cn } from '@/lib/utils'
import { accountKind, networkName } from '@/lib/social'
import { displayText } from '@/lib/mentions'
import type { SocialPlatform } from '@/types'
import { AccountBadge, NetworkLogo } from './NetworkLogo'
import { linkHost, previewSegments, seeMoreCut } from './previewText'

export interface PostPreviewMedia {
  kind: 'image' | 'video'
  url: string
  thumbnail_url?: string | null
  alt_text?: string | null
  width?: number | null
  height?: number | null
}

export interface PostPreviewLinkCard {
  url: string
  title?: string | null
  description?: string | null
  image_url?: string | null
  site_name?: string | null
}

/** What a post will look like, from the API's post preview or built from the composer. */
export interface PostPreviewData {
  platform: string | null
  status?: string
  scheduled_for?: string | null
  published_at?: string | null
  content: string
  thread_replies?: string[]
  external_post_url?: string | null
  account: {
    name: string
    handle?: string | null
    avatar_url?: string | null
    account_type?: string | null
    platform?: string | null
  } | null
  media: PostPreviewMedia[]
  link_preview?: PostPreviewLinkCard | null
  youtube?: { title?: string | null; description?: string | null } | null
}

/**
 * The post as it will appear in the network's feed: who posts, the text as the network
 * cuts it, images in the network's layout, a video player, a carousel or a link card.
 * It is a close likeness, not a pixel copy of each network.
 */
export function PostPreview({ openable = [], ...card }: Parameters<typeof PostCard>[0] & { openable?: readonly string[] }) {
  return <Openable.Provider value={openable}><PostCard {...card} /></Openable.Provider>
}

function PostCard({
  preview,
  timeLabel,
  className,
}: {
  preview: PostPreviewData
  /** How the post's time reads in the header, e.g. "Tue 10:30 AM". */
  timeLabel?: string
  className?: string
}) {
  const platform = preview.platform ?? preview.account?.platform ?? null
  if (platform === 'instagram') return <InstagramPost preview={preview} timeLabel={timeLabel} className={className} />
  if (platform === 'youtube') return <YoutubePost preview={preview} timeLabel={timeLabel} className={className} />
  const threaded = platform === 'twitter' || platform === 'threads' || platform === 'bluesky'
  const replies = threaded ? (preview.thread_replies ?? []).filter((reply) => reply.trim()) : []
  return (
    <article
      aria-label={`Preview on ${networkName(platform)}`}
      className={cn('w-full overflow-hidden rounded-lg border border-border-subtle bg-surface-raised text-text-primary', className)}
    >
      <div className={cn(replies.length && 'relative')}>
        <Header preview={preview} platform={platform} timeLabel={timeLabel} />
        <div className="px-4 pb-3">
          <PostText text={preview.content} platform={platform} />
        </div>
        <Media media={preview.media} platform={platform} />
        {!preview.media.length && preview.link_preview && <LinkCard card={preview.link_preview} platform={platform} />}
        <Actions platform={platform} />
      </div>
      {replies.map((reply, index) => (
        <div key={index} className="border-t border-border-subtle">
          <Header preview={preview} platform={platform} timeLabel={timeLabel} />
          <div className="px-4 pb-3">
            <PostText text={reply} platform={platform} />
          </div>
          <Actions platform={platform} />
        </div>
      ))}
    </article>
  )
}

function Header({ preview, platform, timeLabel }: { preview: PostPreviewData; platform: string | null; timeLabel?: string }) {
  const account = preview.account
  const kind = account?.account_type && platform ? accountKind({ platform: platform as SocialPlatform, account_type: account.account_type as 'personal' | 'organization' }) : null
  const secondary = [
    account?.handle && (platform === 'twitter' || platform === 'bluesky' || platform === 'threads') ? `@${account.handle.replace(/^@/, '')}` : kind,
    timeLabel,
  ].filter(Boolean).join(' · ')
  return (
    <header className="flex items-start gap-3 px-4 pb-2 pt-3">
      <AccountBadge platform={null} name={account?.name ?? 'No account'} avatarUrl={account?.avatar_url} size="md" />
      <div className="min-w-0 flex-1">
        <p className="truncate text-sm font-semibold">{account?.name ?? 'No account chosen'}</p>
        {secondary && <p className="truncate text-xs text-text-secondary">{secondary}</p>}
      </div>
      <NetworkLogo platform={platform} label className="mt-0.5 h-5 w-5" />
    </header>
  )
}

/** The addresses a preview's reader can open: the post's own short links. */
const Openable = createContext<readonly string[]>([])

function LinkWord({ text }: { text: string }) {
  const openable = useContext(Openable)
  return openable.includes(text)
    ? <a href={text} target="_blank" rel="noreferrer" className="text-text-link hover:underline">{text}</a>
    : <span className="text-text-link">{text}</span>
}

function PostText({ text: stored, platform }: { text: string; platform: string | null }) {
  const [open, setOpen] = useState(false)
  const text = displayText(stored)
  if (!text.trim()) return <p className="text-sm text-text-tertiary">No text yet.</p>
  const cut = open ? null : seeMoreCut(text, platform)
  const shown = cut == null ? text : text.slice(0, cut).trimEnd()
  return (
    <p className="whitespace-pre-wrap break-words text-sm leading-relaxed">
      {previewSegments(shown).map((segment, index) =>
        segment.kind === 'text' ? (
          <span key={index}>{segment.text}</span>
        ) : (
          <LinkWord key={index} text={segment.text} />
        ),
      )}
      {cut != null && (
        <>
          {'… '}
          <button type="button" onClick={() => setOpen(true)} className="text-text-secondary hover:underline">
            {platform === 'facebook' ? 'See more' : 'more'}
          </button>
        </>
      )}
    </p>
  )
}

function Media({ media, platform }: { media: PostPreviewMedia[]; platform: string | null }) {
  if (!media.length) return null
  const video = media.find((item) => item.kind === 'video')
  if (video) return <VideoPlayer item={video} />
  const only = media.length === 1 ? media[0] : undefined
  if (only) {
    const item = only
    return (
      <div className={cn(platform === 'twitter' || platform === 'bluesky' || platform === 'threads' ? 'px-4 pb-3' : '')}>
        <img
          src={item.url}
          alt={item.alt_text ?? ''}
          className={cn(
            'max-h-[32rem] w-full bg-surface-muted object-cover',
            (platform === 'twitter' || platform === 'bluesky' || platform === 'threads') && 'rounded-xl border border-border-subtle',
          )}
        />
      </div>
    )
  }
  if (platform === 'threads') return <Carousel media={media} square={false} />
  const rounded = platform === 'twitter' || platform === 'bluesky'
  const shown = media.slice(0, 4)
  const extra = media.length - shown.length
  return (
    <div className={cn(rounded && 'px-4 pb-3')}>
      <div
        className={cn(
          'grid gap-0.5 overflow-hidden bg-surface-muted',
          rounded && 'rounded-xl border border-border-subtle',
          shown.length === 2 ? 'grid-cols-2' : 'grid-cols-2 grid-rows-2',
        )}
        data-testid="preview-grid"
      >
        {shown.map((item, index) => (
          <div
            key={index}
            className={cn(
              'relative bg-surface-muted',
              shown.length === 2 ? 'aspect-[4/5]' : 'aspect-square',
              shown.length === 3 && index === 0 && 'row-span-2 aspect-auto',
            )}
          >
            <img src={item.url} alt={item.alt_text ?? ''} className="absolute inset-0 h-full w-full object-cover" />
            {extra > 0 && index === shown.length - 1 && (
              <span className="absolute inset-0 flex items-center justify-center bg-black/50 text-2xl font-semibold text-white">
                +{extra}
              </span>
            )}
          </div>
        ))}
      </div>
    </div>
  )
}

function VideoPlayer({ item }: { item: PostPreviewMedia }) {
  return (
    // biome-ignore lint/a11y/useMediaCaption: the post's own video; captions are the network's
    <video
      src={item.url}
      poster={item.thumbnail_url ?? undefined}
      controls
      preload="metadata"
      className="max-h-[32rem] w-full bg-black"
      aria-label={item.alt_text || 'Video'}
    />
  )
}

function Carousel({ media, square = true }: { media: PostPreviewMedia[]; square?: boolean }) {
  const [index, setIndex] = useState(0)
  const item = media[Math.min(index, media.length - 1)]
  const last = media.length - 1
  if (!item) return null
  return (
    <div className="relative bg-surface-muted" role="group" aria-roledescription="carousel" aria-label={`${media.length} images`}>
      <div className={cn('relative w-full overflow-hidden', square ? 'aspect-square' : 'aspect-[4/5]')}>
        {item.kind === 'video' ? (
          <VideoPlayer item={item} />
        ) : (
          <img src={item.url} alt={item.alt_text ?? ''} className="absolute inset-0 h-full w-full object-cover" />
        )}
      </div>
      <span className="absolute right-3 top-3 rounded-full bg-black/60 px-2 py-0.5 text-xs text-white" aria-live="polite">
        {index + 1}/{media.length}
      </span>
      {index > 0 && (
        <button
          type="button"
          onClick={() => setIndex(index - 1)}
          aria-label="Previous image"
          className="absolute left-2 top-1/2 -translate-y-1/2 rounded-full bg-white/90 p-1 text-black shadow"
        >
          <ChevronLeft className="h-4 w-4" />
        </button>
      )}
      {index < last && (
        <button
          type="button"
          onClick={() => setIndex(index + 1)}
          aria-label="Next image"
          className="absolute right-2 top-1/2 -translate-y-1/2 rounded-full bg-white/90 p-1 text-black shadow"
        >
          <ChevronRight className="h-4 w-4" />
        </button>
      )}
      <div className="absolute bottom-2 left-0 right-0 flex justify-center gap-1" aria-hidden>
        {media.map((_, dot) => (
          <span key={dot} className={cn('h-1.5 w-1.5 rounded-full', dot === index ? 'bg-white' : 'bg-white/50')} />
        ))}
      </div>
    </div>
  )
}

function LinkCard({ card, platform }: { card: PostPreviewLinkCard; platform: string | null }) {
  const rounded = platform === 'twitter' || platform === 'bluesky' || platform === 'threads'
  return (
    <div className={cn(rounded && 'px-4 pb-3')}>
      <a
        href={card.url}
        target="_blank"
        rel="noreferrer noopener"
        className={cn('block overflow-hidden bg-surface-muted', rounded && 'rounded-xl border border-border-subtle')}
        data-testid="preview-link-card"
      >
        {card.image_url && <img src={card.image_url} alt="" className="aspect-[1.91/1] w-full object-cover" />}
        <div className="space-y-0.5 px-3 py-2">
          <p className="truncate text-xs uppercase tracking-wide text-text-secondary">{card.site_name || linkHost(card.url)}</p>
          {card.title && <p className="line-clamp-2 text-sm font-semibold">{card.title}</p>}
          {card.description && platform !== 'linkedin' && <p className="line-clamp-2 text-xs text-text-secondary">{card.description}</p>}
        </div>
      </a>
    </div>
  )
}

function Actions({ platform }: { platform: string | null }) {
  const icons: { Icon: React.ElementType; label: string }[] =
    platform === 'linkedin'
      ? [{ Icon: ThumbsUp, label: 'Like' }, { Icon: MessageCircle, label: 'Comment' }, { Icon: Repeat2, label: 'Repost' }, { Icon: Send, label: 'Send' }]
      : platform === 'facebook'
        ? [{ Icon: ThumbsUp, label: 'Like' }, { Icon: MessageCircle, label: 'Comment' }, { Icon: Share, label: 'Share' }]
        : [{ Icon: MessageCircle, label: '' }, { Icon: Repeat2, label: '' }, { Icon: Heart, label: '' }, { Icon: Share, label: '' }]
  return (
    <div
      className={cn(
        'flex px-4 py-2 text-text-secondary',
        platform === 'linkedin' || platform === 'facebook' ? 'justify-around border-t border-border-subtle' : 'justify-between',
      )}
      aria-hidden
    >
      {icons.map(({ Icon, label }, index) => (
        <span key={index} className="inline-flex items-center gap-1.5 text-xs font-medium">
          <Icon className="h-4 w-4" />
          {label}
        </span>
      ))}
    </div>
  )
}

function InstagramPost({ preview, timeLabel, className }: { preview: PostPreviewData; timeLabel?: string; className?: string }) {
  const name = preview.account?.handle?.replace(/^@/, '') || preview.account?.name || 'No account chosen'
  return (
    <article
      aria-label="Preview on Instagram"
      className={cn('w-full overflow-hidden rounded-lg border border-border-subtle bg-surface-raised text-text-primary', className)}
    >
      <header className="flex items-center gap-3 px-3 py-2.5">
        <AccountBadge platform={null} name={preview.account?.name} avatarUrl={preview.account?.avatar_url} size="sm" />
        <p className="min-w-0 flex-1 truncate text-sm font-semibold">{name}</p>
        <NetworkLogo platform="instagram" label className="h-5 w-5" />
      </header>
      {preview.media.length > 1 ? (
        <Carousel media={preview.media} />
      ) : preview.media[0]?.kind === 'video' ? (
        <VideoPlayer item={preview.media[0]} />
      ) : preview.media[0] ? (
        <img src={preview.media[0].url} alt={preview.media[0].alt_text ?? ''} className="aspect-square w-full bg-surface-muted object-cover" />
      ) : (
        <div className="flex aspect-square w-full items-center justify-center bg-surface-muted px-6 text-center text-sm text-text-secondary">
          Instagram needs an image or video.
        </div>
      )}
      <div className="flex items-center gap-4 px-3 pt-2.5 text-text-primary" aria-hidden>
        <Heart className="h-5 w-5" />
        <MessageCircle className="h-5 w-5" />
        <Send className="h-5 w-5" />
        <Bookmark className="ml-auto h-5 w-5" />
      </div>
      <div className="px-3 pb-3 pt-2 text-sm">
        <span className="mr-1.5 font-semibold">{name}</span>
        <PostTextInline text={preview.content} />
        {timeLabel && <p className="mt-1 text-xs uppercase text-text-tertiary">{timeLabel}</p>}
      </div>
    </article>
  )
}

function PostTextInline({ text: stored }: { text: string }) {
  const [open, setOpen] = useState(false)
  const text = displayText(stored)
  const cut = open ? null : seeMoreCut(text, 'instagram')
  const shown = cut == null ? text : text.slice(0, cut).trimEnd()
  return (
    <span className="whitespace-pre-wrap break-words">
      {previewSegments(shown).map((segment, index) =>
        segment.kind === 'text' ? <span key={index}>{segment.text}</span> : <LinkWord key={index} text={segment.text} />,
      )}
      {cut != null && (
        <>
          {'… '}
          <button type="button" onClick={() => setOpen(true)} className="text-text-secondary">more</button>
        </>
      )}
    </span>
  )
}

function YoutubePost({ preview, timeLabel, className }: { preview: PostPreviewData; timeLabel?: string; className?: string }) {
  const video = preview.media.find((item) => item.kind === 'video')
  return (
    <article
      aria-label="Preview on YouTube"
      className={cn('w-full overflow-hidden rounded-lg border border-border-subtle bg-surface-raised text-text-primary', className)}
    >
      {video ? (
        <VideoPlayer item={video} />
      ) : (
        <div className="flex aspect-video w-full items-center justify-center bg-black text-sm text-white/80">YouTube needs a video.</div>
      )}
      <div className="flex gap-3 p-3">
        <AccountBadge platform={null} name={preview.account?.name} avatarUrl={preview.account?.avatar_url} size="md" />
        <div className="min-w-0 flex-1">
          <p className="line-clamp-2 text-sm font-semibold">{preview.youtube?.title || preview.content.split('\n')[0] || 'Untitled video'}</p>
          <p className="truncate text-xs text-text-secondary">{[preview.account?.name, timeLabel].filter(Boolean).join(' · ')}</p>
        </div>
        <NetworkLogo platform="youtube" label className="h-5 w-5" />
      </div>
      {(preview.youtube?.description || preview.content) && (
        <div className="px-3 pb-3">
          <PostText text={preview.youtube?.description || preview.content} platform="youtube" />
        </div>
      )}
    </article>
  )
}
