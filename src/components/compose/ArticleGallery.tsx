import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { ChevronLeftIcon, ChevronRightIcon } from '@olli-social/icons/react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { rssFeedsApi } from '@/api/rssFeeds'
import { Button } from '@/components/ui/button'
import type { RssFeedItem } from '@/types'

interface ArticleGalleryProps {
  activeCampaignId: string | null
  onArticleSelect: (item: RssFeedItem) => void
}

const PER_PAGE = 4
const shortDate = (iso: string) => new Date(iso).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })

// Latest articles as a list of titles, without the generated covers (spec 5.3).
// Choosing one adds its link to the post. Compose shows it as a "Start from" tab,
// so the tab names it and this has no heading of its own.
export function ArticleGallery({ activeCampaignId, onArticleSelect }: ArticleGalleryProps) {
  const { workspaceId } = useWorkspace()
  const [page, setPage] = useState(1)

  const query = useQuery({
    queryKey: ['rss-feed-items', workspaceId, page, PER_PAGE],
    queryFn: () => rssFeedsApi.listItems(workspaceId, { page, per_page: PER_PAGE }),
    enabled: !!workspaceId,
  })

  const items = query.data?.items ?? []
  const meta = query.data?.meta

  if (!query.isLoading && !items.length && page === 1) {
    return <p className="text-sm text-text-secondary">No articles yet. New items from your workspace's RSS feeds show here.</p>
  }

  return (
    <div>
      <div className="flex min-h-8 items-center justify-between gap-3 border-b border-border-default pb-2">
        <p className="text-sm text-text-secondary">Choose an article to add its link to the post.</p>
        {meta && meta.total_pages > 1 && (
          <div className="flex shrink-0 items-center gap-1 whitespace-nowrap text-sm text-text-secondary">
            <Button variant="ghost" size="icon" className="h-8 w-8" disabled={page === 1} onClick={() => setPage((p) => p - 1)} aria-label="Newer articles">
              <ChevronLeftIcon className="h-4 w-4" aria-hidden />
            </Button>
            <span aria-live="polite">{page} of {meta.total_pages}</span>
            <Button variant="ghost" size="icon" className="h-8 w-8" disabled={page === meta.total_pages} onClick={() => setPage((p) => p + 1)} aria-label="Older articles">
              <ChevronRightIcon className="h-4 w-4" aria-hidden />
            </Button>
          </div>
        )}
      </div>
      {query.isLoading ? (
        <p className="py-3 text-sm text-text-tertiary">Loading articles…</p>
      ) : (
        <ul className="divide-y divide-border-subtle border-b border-border-subtle">
          {items.map((item) => {
            const inCampaign = !!activeCampaignId && !!item.campaign_ids?.includes(activeCampaignId)
            const meta = [item.feed_name, item.published_at && shortDate(item.published_at), inCampaign && 'This campaign'].filter(Boolean).join(' · ')
            return (
              <li key={item.id}>
                <button
                  type="button"
                  onClick={() => onArticleSelect(item)}
                  className="block w-full py-3 text-left hover:bg-surface-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                  aria-label={`Add to the post: ${item.title}`}
                >
                  <span className="block text-sm font-semibold text-text-primary">{item.title}</span>
                  {meta && <span className="block text-sm text-text-secondary">{meta}</span>}
                </button>
              </li>
            )
          })}
        </ul>
      )}
    </div>
  )
}
