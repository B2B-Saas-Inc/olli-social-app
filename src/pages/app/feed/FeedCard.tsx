import { useNavigate } from 'react-router-dom'
import { ExternalLink, Play, Rss } from 'lucide-react'
import {
  CheckIcon,
  MessageSquareTextIcon,
  PinIcon,
  QuoteIcon,
  Repeat2Icon,
  ScissorsIcon,
  SquarePenIcon,
  WorkflowIcon,
  ZapIcon,
} from '@olli-social/icons/react'
import type { FeedItem } from '@/api/feed'
import { AccountBadge } from '@/components/social/NetworkLogo'
import { Button } from '@/components/ui/button'
import { useFeedPicture } from '@/hooks/useFeedPicture'
import { networkName } from '@/lib/social'
import { parseSocialUrl } from '@/lib/socialUrlParser'
import { cn } from '@/lib/utils'
import { automationMarkText, pictureAlt } from '@/utils/feedMarks'

const SOURCE_LABEL: Record<FeedItem['source_type'], string> = {
  company_post: 'Company page',
  member_post: 'Member post',
  rss_item: 'RSS feed',
  clip: 'Clipped',
}

export const shortDate = (iso: string) =>
  new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })

const isPost = (item: FeedItem) => item.source_type === 'company_post' || item.source_type === 'member_post'

// The text Compose starts from for "Write a post" (the link and the quote) or
// "Reshare" (the post's own link).
export function composeText(item: FeedItem) {
  if (isPost(item)) return item.url.startsWith('http') ? item.url : (item.body_text ?? '')
  return [item.quote ? `"${item.quote}"` : null, item.url].filter(Boolean).join('\n\n')
}

// The item's picture in a box every card shares, so rows line up. The picture is
// shown whole inside it, never cropped (spec 6.3).
function FeedPicture({ workspaceId, item }: { workspaceId: string; item: FeedItem }) {
  const copy = useFeedPicture(workspaceId, item.image_path ? item.id : null)
  const src = copy ?? (item.image_path ? null : item.media?.thumbnail_url)
  const video = item.media?.kind === 'video'

  if (!item.image_path && !item.media) {
    // A post without a picture is text only; a link gets a plain strip (6.3).
    if (isPost(item) || item.image_pending) return null
    return (
      <div className="flex h-[72px] items-center justify-center rounded-md bg-surface-muted text-sm text-text-tertiary">
        No preview image
      </div>
    )
  }
  return (
    <div className="relative flex aspect-[4/3] items-center justify-center rounded-md bg-surface-muted">
      {src && (
        <img src={src} alt={isPost(item) && !item.image_alt ? '' : pictureAlt(item)} loading="lazy"
          className="block h-full w-full rounded-md object-contain" data-feed-picture />
      )}
      {video && (
        <span className="absolute rounded-full bg-black/60 p-3 text-white">
          <Play className="h-5 w-5 fill-current" aria-hidden /><span className="sr-only">Video</span>
        </span>
      )}
    </div>
  )
}

/** Who posted and where, or which site a link is from. */
function Source({ item }: { item: FeedItem }) {
  const when = shortDate((isPost(item) && item.published_at) || item.created_at)
  if (isPost(item)) {
    const platform = item.platform ?? parseSocialUrl(item.url)?.platform ?? null
    const community = platform === 'reddit' ? item.site_name : null
    const name = item.posted_by?.name ?? item.submitted_by?.display_name ?? item.site_name ?? SOURCE_LABEL[item.source_type]
    return (
      <div className="flex min-w-0 items-center gap-3">
        <AccountBadge platform={platform} name={name} avatarUrl={item.posted_by?.avatar_url} size="md" />
        <div className="min-w-0">
          <p className="truncate text-sm font-semibold text-text-primary">{name}</p>
          <p className="truncate text-sm text-text-secondary">{[community ?? networkName(platform), when].join(' · ')}</p>
        </div>
      </div>
    )
  }
  const Icon = item.source_type === 'rss_item' ? Rss : ScissorsIcon
  return (
    <div className="flex min-w-0 items-center gap-3">
      <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-fill-brand-subtle text-icon-link">
        <Icon className="h-5 w-5" aria-hidden />
      </span>
      <div className="min-w-0">
        <p className="truncate text-sm font-semibold text-text-primary">{item.site_name || SOURCE_LABEL[item.source_type]}</p>
        <p className="truncate text-sm text-text-secondary">{SOURCE_LABEL[item.source_type]} · {when}</p>
      </div>
    </div>
  )
}

function Mark({ icon: Icon, children }: { icon: typeof QuoteIcon; children: React.ReactNode }) {
  return (
    <li className="flex gap-2 text-sm text-text-secondary">
      <Icon size={16} className="mt-0.5 shrink-0 text-icon-secondary" aria-hidden />
      <span className="min-w-0">{children}</span>
    </li>
  )
}

interface FeedCardProps {
  workspaceId: string
  item: FeedItem
  isAdmin: boolean
  /** Approve and Dismiss, on the Approvals tab. */
  reviewing?: boolean
  /** The card a link named (/feed?item=), outlined until another is chosen. */
  highlighted?: boolean
  busy?: boolean
  onAction: (item: FeedItem, action: 'approve' | 'dismiss' | 'pin' | 'unpin') => void
  onUse: (item: FeedItem, action: 'reshare' | 'write_post') => void
  /** Opens the post as its network shows it. */
  onPreview: (item: FeedItem) => void
}

export function FeedCard({ workspaceId, item, isAdmin, reviewing, highlighted, busy, onAction, onUse, onPreview }: FeedCardProps) {
  const navigate = useNavigate()
  const post = isPost(item)
  const views = item.platform === 'reddit' || item.platform === 'youtube' || parseSocialUrl(item.url)?.platform === 'reddit'
  const live = item.url.startsWith('http')
  const text = item.body_text || item.title || item.url
  const hasPicture = !!(item.image_path || item.media)

  const use = (action: 'reshare' | 'write_post') => {
    onUse(item, action)
    navigate(`/compose?${new URLSearchParams({ text: composeText(item) })}`)
  }

  return (
    <article
      id={`feed-card-${item.id}`}
      tabIndex={-1}
      className={cn(
        'flex flex-col gap-3 rounded-lg border border-border-subtle bg-surface-raised p-4 focus-visible:outline-none',
        highlighted && 'ring-2 ring-fill-brand ring-offset-2 ring-offset-surface-canvas',
      )}
      aria-labelledby={`feed-item-${item.id}`}
      aria-current={highlighted ? 'true' : undefined}
    >
      <Source item={item} />

      {post ? (
        <button
          type="button"
          onClick={() => onPreview(item)}
          disabled={!item.calendar_event_id}
          className="flex flex-1 flex-col gap-3 rounded-md text-left focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
        >
          {hasPicture ? (
            <span id={`feed-item-${item.id}`} className="line-clamp-4 whitespace-pre-line break-words text-text-primary">{text}</span>
          ) : (
            // A post without a picture shows its words where the picture would be.
            <span className="flex w-full flex-1 items-center rounded-md bg-surface-muted p-5">
              <span id={`feed-item-${item.id}`} className={cn('whitespace-pre-line break-words text-text-primary',
                text.length <= 160 ? 'line-clamp-6 text-xl font-medium leading-snug' : 'line-clamp-[10]')}>{text}</span>
            </span>
          )}
          {hasPicture && <span className="mt-auto block w-full"><FeedPicture workspaceId={workspaceId} item={item} /></span>}
          <span className="sr-only">Open the preview</span>
        </button>
      ) : (
        <>
          <h3 id={`feed-item-${item.id}`} className="text-base font-medium text-text-primary">
            <a href={item.url} target="_blank" rel="noreferrer noopener" className="line-clamp-3 hover:underline">
              {item.title || item.url}
            </a>
          </h3>
          {item.description && !item.quote && <p className="line-clamp-2 text-sm text-text-secondary">{item.description}</p>}
          <div className="mt-auto"><FeedPicture workspaceId={workspaceId} item={item} /></div>
        </>
      )}

      {(item.quote || item.note || item.amplify_requested_by || item.automation_scheduled || item.additional_clips.length > 0 || reviewing) && (
        <ul className="flex flex-col gap-2">
          {item.quote && (
            <Mark icon={QuoteIcon}>
              <q className="border-l-2 border-border-brand-subtle pl-2 italic">{item.quote}</q>
            </Mark>
          )}
          {item.note && <Mark icon={MessageSquareTextIcon}>{item.note}</Mark>}
          {item.additional_clips.map((clip) => (
            <Mark key={clip.at} icon={MessageSquareTextIcon}>
              {clip.submitted_by?.display_name ?? 'Someone'} clipped it too
              {clip.quote ? `: "${clip.quote}"` : ''}
              {clip.note ? ` (${clip.note})` : ''}
            </Mark>
          ))}
          {item.amplify_requested_by && (
            <Mark icon={ZapIcon}>{item.amplify_requested_by.display_name} asked the team to amplify this</Mark>
          )}
          {item.automation_scheduled && (
            <Mark icon={WorkflowIcon}>
              {item.automation_post ? automationMarkText(item.automation_post) : 'An automation has already scheduled a post from it'}
            </Mark>
          )}
          {reviewing && item.submitted_by && (
            <Mark icon={SquarePenIcon}>Clipped by {item.submitted_by.display_name}</Mark>
          )}
        </ul>
      )}

      {post && item.impressions != null && (
        <p className="text-sm text-text-secondary">
          <span className="font-semibold tabular-nums text-text-primary">{item.impressions.toLocaleString()}</span> {views ? 'views' : 'impressions'}
        </p>
      )}

      <div className="flex items-center gap-2 border-t border-border-subtle pt-3">
        {reviewing ? (
          isAdmin && (
            <>
              <Button size="sm" onClick={() => onAction(item, 'approve')} disabled={busy}>
                <CheckIcon size={16} aria-hidden /> Approve
              </Button>
              <Button size="sm" variant="ghost" onClick={() => onAction(item, 'dismiss')} disabled={busy}>
                Dismiss
              </Button>
            </>
          )
        ) : (
          <>
            {post ? (
              <Button size="sm" variant="outline" onClick={() => use('reshare')}>
                <Repeat2Icon size={16} aria-hidden /> Reshare
              </Button>
            ) : (
              <Button size="sm" variant="outline" onClick={() => use('write_post')}>
                <SquarePenIcon size={16} aria-hidden /> Write a post
              </Button>
            )}
            {post && live && (
              <Button asChild size="sm" variant="ghost">
                <a href={item.url} target="_blank" rel="noreferrer noopener">
                  <ExternalLink className="h-4 w-4" aria-hidden /> View live<span className="sr-only"> (opens in a new tab)</span>
                </a>
              </Button>
            )}
            {isAdmin ? (
              <button
                type="button"
                className={cn(
                  'ml-auto inline-flex h-8 w-8 items-center justify-center rounded-md text-icon-secondary transition-colors hover:bg-fill-ghost-neutral-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
                  item.pinned && 'bg-fill-brand-subtle text-icon-link',
                )}
                aria-pressed={item.pinned}
                aria-label={item.pinned ? 'Unpin from the dashboard' : 'Pin to the dashboard'}
                title={item.pinned ? 'Unpin from the dashboard' : 'Pin to the dashboard'}
                disabled={busy}
                onClick={() => onAction(item, item.pinned ? 'unpin' : 'pin')}
              >
                <PinIcon size={16} aria-hidden fill={item.pinned ? 'currentColor' : 'none'} />
              </button>
            ) : (
              item.pinned && (
                <span className="ml-auto inline-flex items-center gap-1 text-xs text-text-tertiary">
                  <PinIcon size={14} aria-hidden /> Pinned
                </span>
              )
            )}
          </>
        )}
      </div>
    </article>
  )
}
