import { Fragment, useState } from 'react'
import { ChevronRight, ExternalLink, FileText, Play } from 'lucide-react'
import { SortableHeader, useSort } from '@/components/shared/SortableHeader'
import { NetworkLogo } from '@/components/social/NetworkLogo'
import { PostPreviewDialog } from '@/components/social/PostPreviewDialog'
import { Button } from '@/components/ui/button'
import { useFeedPicture } from '@/hooks/useFeedPicture'
import { networkName } from '@/lib/social'
import { sortRows, type SortValue } from '@/lib/sortRows'
import { cn, formatDate, formatNumber } from '@/lib/utils'
import type { PostAnalyticsEntry } from '@/types/analytics'
import { groupPosts, type PostGroup } from '@/utils/tabSentences'

const FIRST = 10
const NO_READING = <span className="text-text-secondary">No reading</span>
type Metric = 'impressions' | 'likes' | 'comments' | 'shares'
type Column = 'text' | 'published' | Metric | 'rate'
const METRICS: { key: Metric; label: string }[] = [
  { key: 'impressions', label: 'Impressions' }, { key: 'likes', label: 'Likes' }, { key: 'comments', label: 'Comments' }, { key: 'shares', label: 'Shares' },
]

/** The figures only Reddit has, in one line: "98% upvoted · 1 repost · 1 award · Most views from Finland (76.6%)". */
function redditInsights(post: PostAnalyticsEntry): string {
  const { upvote_ratio: ratio, reposts, awards, top_countries: countries } = post.insights ?? {}
  const top = countries?.[0]
  return [
    ratio != null && `${ratio}% upvoted`,
    reposts ? `${formatNumber(reposts)} ${reposts === 1 ? 'repost' : 'reposts'}` : null,
    awards ? `${formatNumber(awards)} ${awards === 1 ? 'award' : 'awards'}` : null,
    top && `Most views from ${top.name} (${top.percent}%)`,
  ].filter(Boolean).join(' · ')
}

function Thumbnail({ workspaceId, posts }: { workspaceId: string; posts: PostAnalyticsEntry[] }) {
  const media = posts.find((post) => post.media?.thumbnail_url)?.media ?? posts.find((post) => post.media)?.media
  const copy = useFeedPicture(workspaceId, media ? null : posts.find((post) => post.feed_item_id)?.feed_item_id)
  const src = media?.thumbnail_url ?? copy
  return (
    <span className="relative flex h-12 w-12 shrink-0 items-center justify-center overflow-hidden rounded-md bg-surface-muted text-icon-secondary" aria-hidden>
      {src ? <img src={src} alt="" loading="lazy" className="h-full w-full object-cover" /> : media?.kind !== 'video' && <FileText className="h-5 w-5" />}
      {media?.kind === 'video' && (
        <span className="absolute inset-0 flex items-center justify-center">
          <span className="rounded-full bg-black/60 p-1.5 text-white"><Play className="h-3 w-3 fill-current" /></span>
        </span>
      )}
    </span>
  )
}

/** Each network the post went to. One with an address opens the live post. */
function LiveLinks({ posts }: { posts: PostAnalyticsEntry[] }) {
  return (
    <span className="flex w-[108px] flex-wrap gap-1">
      {posts.map((post) => post.url ? (
        <a key={post.id} href={post.url} target="_blank" rel="noreferrer noopener" title={`View live on ${networkName(post.platform)}`}
          className="inline-flex h-8 w-8 items-center justify-center rounded-md hover:bg-fill-ghost-neutral-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">
          <NetworkLogo platform={post.platform} />
          <span className="sr-only">View live on {networkName(post.platform)} (opens in a new tab)</span>
        </a>
      ) : (
        <span key={post.id} title={`${networkName(post.platform)}: no link to the live post`} className="inline-flex h-8 w-8 items-center justify-center opacity-40">
          <NetworkLogo platform={post.platform} label />
        </span>
      ))}
    </span>
  )
}

const isRead = (post: PostAnalyticsEntry) => post.platform === 'linkedin' || !!post.synced_at

/** Posts with their readings. One post sent to several networks is one row that opens into a line for each. */
export function PostTable({ workspaceId, posts, unavailable }: {
  workspaceId: string
  posts: PostAnalyticsEntry[]
  unavailable: Map<string, Set<string>>
}) {
  const { sort, onSort } = useSort<Column>('impressions')
  const [all, setAll] = useState(false)
  const [open, setOpen] = useState<string[]>([])
  const [shown, setShown] = useState<PostAnalyticsEntry[]>([])

  const missing = (post: PostAnalyticsEntry, metric: Metric): boolean => {
    if (!isRead(post)) return true
    // Reddit shows views and shares only to a post's author, so a post added by someone else has neither.
    if (post.platform === 'reddit' && post.views == null && (metric === 'impressions' || metric === 'shares')) return true
    const none = new Set([...(unavailable.get(post.platform) ?? []), ...(post.unread ?? [])])
    return metric === 'impressions' ? none.has('impressions') && none.has('views') : none.has(metric)
  }
  // A group's total has a reading once any of its networks reports the figure.
  const total = (group: PostGroup<PostAnalyticsEntry>, metric: Metric) =>
    group.totals && !group.posts.every((post) => missing(post, metric)) ? group.totals[metric] : null
  const rate = (group: PostGroup<PostAnalyticsEntry>) => (group.totals && group.totals.impressions > 0 ? group.totals.rate : null)
  const valueOf = (group: PostGroup<PostAnalyticsEntry>): SortValue => {
    if (sort.key === 'text') return group.text || null
    if (sort.key === 'published') return group.published_at
    return sort.key === 'rate' ? rate(group) : total(group, sort.key)
  }
  const groups = sortRows(groupPosts(posts, isRead), valueOf, sort.direction)
  const visible = all ? groups : groups.slice(0, FIRST)
  const header = { sort, onSort }
  const NUM = 'py-3 pl-4 text-right tabular-nums'

  return (
    <>
      <div className="overflow-x-auto">
        <table className="w-full min-w-[980px] text-sm">
          <caption className="sr-only">Readings by post. Choose a column header to sort.</caption>
          <thead>
            <tr className="border-b border-border-brand-subtle text-left text-text-secondary">
              <SortableHeader column="text" {...header}>Post</SortableHeader>
              <th scope="col" className="py-2 pl-4 align-bottom font-medium">View live</th>
              <SortableHeader column="published" numeric className="pl-4" {...header}>Published</SortableHeader>
              {METRICS.map(({ key, label }) => <SortableHeader key={key} column={key} numeric className="pl-4" {...header}>{label}</SortableHeader>)}
              <SortableHeader column="rate" numeric className="pl-4" {...header}>Engagement rate</SortableHeader>
            </tr>
          </thead>
          <tbody>
            {visible.map((group) => {
              const expanded = open.includes(group.key)
              const insights = group.posts.length === 1 ? redditInsights(group.posts[0]!) : ''
              return (
                <Fragment key={group.key}>
                  <tr className={cn('hover:bg-fill-ghost-neutral-hover', !expanded && 'border-b border-border-subtle')}>
                    <th scope="row" className="py-3 pr-2 text-left font-normal">
                      <button type="button" onClick={() => setShown(group.posts)}
                        className="group/post flex w-full items-center gap-3 rounded text-left focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">
                        <Thumbnail workspaceId={workspaceId} posts={group.posts} />
                        <span className="line-clamp-2 min-w-[180px] max-w-[460px] break-words text-text-primary group-hover/post:underline">
                          <span className="sr-only">Preview: </span>{group.text || 'A post with no text'}
                        </span>
                      </button>
                      {insights && <span className="mt-1 block pl-[60px] text-xs text-text-secondary">{insights}</span>}
                      {group.posts.length > 1 && (
                        <button type="button" aria-expanded={expanded}
                          onClick={() => setOpen(expanded ? open.filter((key) => key !== group.key) : [...open, group.key])}
                          className="ml-[60px] mt-1 inline-flex items-center gap-1 rounded text-xs text-text-link hover:underline focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring">
                          <ChevronRight className={cn('h-3.5 w-3.5 transition-transform motion-reduce:transition-none', expanded && 'rotate-90')} aria-hidden />
                          {expanded ? 'Hide' : 'Compare'} {group.posts.length} networks
                        </button>
                      )}
                    </th>
                    <td className="py-3 pl-4"><LiveLinks posts={group.posts} /></td>
                    <td className="whitespace-nowrap py-3 pl-4 text-right text-text-secondary">{group.published_at ? formatDate(group.published_at, 'MMM d') : ''}</td>
                    {METRICS.map(({ key }) => {
                      const value = total(group, key)
                      return <td key={key} className={cn(NUM, key === 'impressions' && 'font-semibold text-text-primary')}>{value == null ? NO_READING : formatNumber(value)}</td>
                    })}
                    <td className={NUM}>{rate(group) == null ? NO_READING : `${rate(group)!.toFixed(2)}%`}</td>
                  </tr>
                  {expanded && group.posts.map((post, i) => (
                    <tr key={post.id} className={cn('bg-surface-muted/50', i === group.posts.length - 1 && 'border-b border-border-subtle')}>
                      <th scope="row" className="py-2 pl-[60px] pr-2 text-left font-normal text-text-primary">
                        <span className="flex items-center gap-2"><NetworkLogo platform={post.platform} />{networkName(post.platform)}</span>
                        {redditInsights(post) && <span className="block text-xs text-text-secondary">{redditInsights(post)}</span>}
                      </th>
                      <td colSpan={2} className="py-2 pl-4">
                        {post.url && (
                          <a href={post.url} target="_blank" rel="noreferrer noopener" className="inline-flex items-center gap-1 text-text-link hover:underline">
                            View live <ExternalLink className="h-3.5 w-3.5" aria-hidden /><span className="sr-only">on {networkName(post.platform)} (opens in a new tab)</span>
                          </a>
                        )}
                      </td>
                      {METRICS.map(({ key }) => <td key={key} className={cn(NUM, 'py-2')}>{missing(post, key) ? NO_READING : formatNumber(post[key])}</td>)}
                      <td className={cn(NUM, 'py-2')}>{isRead(post) && post.impressions > 0 ? `${post.engagement_rate.toFixed(2)}%` : NO_READING}</td>
                    </tr>
                  ))}
                </Fragment>
              )
            })}
          </tbody>
        </table>
      </div>
      {groups.length > FIRST && (
        <Button variant="outline" size="sm" onClick={() => setAll(!all)}>{all ? 'Show fewer' : `Show all ${groups.length} posts`}</Button>
      )}
      <PostPreviewDialog workspaceId={workspaceId} onClose={() => setShown([])}
        posts={shown.map((post) => ({ ...post, text: post.content_preview }))} />
    </>
  )
}
