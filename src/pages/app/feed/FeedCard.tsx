import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import {
  CheckIcon,
  MessageSquareTextIcon,
  PinIcon,
  QuoteIcon,
  Repeat2Icon,
  SquarePenIcon,
  WorkflowIcon,
  ZapIcon,
} from '@olli-social/icons/react'
import { feedApi, type FeedItem } from '@/api/feed'
import { Button } from '@/components/ui/button'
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

// The item's picture, from Olli's own copy (the API needs the session, so it is
// fetched, not linked). Width and height reserve the space before it loads.
function FeedPicture({ workspaceId, item }: { workspaceId: string; item: FeedItem }) {
  const [src, setSrc] = useState<string | null>(null)

  useEffect(() => {
    if (!item.image_path) return
    let url: string | null = null
    let stale = false
    feedApi
      .image(workspaceId, item.id, 'card')
      .then((blob) => {
        if (stale) return
        url = URL.createObjectURL(blob)
        setSrc(url)
      })
      .catch(() => undefined)
    return () => {
      stale = true
      if (url) URL.revokeObjectURL(url)
    }
  }, [workspaceId, item.id, item.image_path])

  if (!item.image_path) {
    // A post without a picture is text only; a link gets a plain strip (6.3).
    if (isPost(item) || item.image_pending) return null
    return (
      <div className="flex h-[72px] items-center justify-center rounded-md bg-surface-muted text-sm text-text-tertiary">
        No preview image
      </div>
    )
  }

  // The recorded size reserves the space while the picture loads. Once it has
  // loaded, the picture sets its own height, so a wrong record never crops it.
  const ratio = item.image_width && item.image_height ? `${item.image_width} / ${item.image_height}` : '1.91 / 1'
  if (!src) return <div className="rounded-md bg-surface-muted" style={{ aspectRatio: ratio }} aria-hidden />
  return (
    // Whole and uncropped: the card's full width at the picture's own ratio.
    <img
      src={src}
      alt={pictureAlt(item)}
      width={item.image_width ?? undefined}
      height={item.image_height ?? undefined}
      className="block h-auto w-full rounded-md bg-surface-muted"
      data-feed-picture
    />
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
}

export function FeedCard({ workspaceId, item, isAdmin, reviewing, highlighted, busy, onAction, onUse }: FeedCardProps) {
  const navigate = useNavigate()
  const post = isPost(item)
  const meta = [
    item.site_name || SOURCE_LABEL[item.source_type],
    shortDate(item.created_at),
    post && item.impressions != null ? `${item.impressions.toLocaleString()} ${parseSocialUrl(item.url)?.platform === 'reddit' ? 'views' : 'impressions'}` : null,
  ].filter(Boolean)

  const use = (action: 'reshare' | 'write_post') => {
    onUse(item, action)
    navigate(`/compose?${new URLSearchParams({ text: composeText(item) })}`)
  }

  return (
    <article
      id={`feed-card-${item.id}`}
      tabIndex={-1}
      className={cn(
        'flex flex-col gap-3 rounded-lg border border-border-subtle bg-surface-raised p-3 focus-visible:outline-none',
        highlighted && 'ring-2 ring-fill-brand ring-offset-2 ring-offset-surface-canvas',
      )}
      aria-labelledby={`feed-item-${item.id}`}
      aria-current={highlighted ? 'true' : undefined}
    >
      <FeedPicture workspaceId={workspaceId} item={item} />

      <div className="flex flex-col gap-1 px-1">
        {post ? (
          <p id={`feed-item-${item.id}`} className="line-clamp-5 whitespace-pre-line text-text-primary">
            {item.body_text || item.title || item.url}
          </p>
        ) : (
          <h3 id={`feed-item-${item.id}`} className="text-base font-medium text-text-primary">
            <a href={item.url} target="_blank" rel="noreferrer noopener" className="hover:underline">
              {item.title || item.url}
            </a>
          </h3>
        )}
        <p className="text-sm text-text-tertiary">{meta.join(' · ')}</p>
      </div>

      {(item.quote || item.note || item.amplify_requested_by || item.automation_scheduled || item.additional_clips.length > 0 || reviewing) && (
        <ul className="flex flex-col gap-2 px-1">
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

      <div className="mt-auto flex items-center gap-2 px-1">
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
