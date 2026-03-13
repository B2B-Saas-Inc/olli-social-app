import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { ExternalLink, ChevronLeft, ChevronRight, Rss } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { rssFeedsApi } from '@/api/rssFeeds'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { cn } from '@/lib/utils'
import type { RssFeedItem } from '@/types'

interface ArticleGalleryProps {
  activeCampaignId: string | null
  onArticleSelect: (item: RssFeedItem) => void
}

function ArticleCard({
  item,
  activeCampaignId,
  onSelect,
}: {
  item: RssFeedItem
  activeCampaignId: string | null
  onSelect: (item: RssFeedItem) => void
}) {
  const isInCampaign = activeCampaignId && item.campaign_ids?.includes(activeCampaignId)

  return (
    <div
      className={cn(
        'group relative flex-shrink-0 w-56 rounded-lg border bg-card overflow-hidden cursor-pointer transition-all hover:shadow-md hover:border-primary/40',
        isInCampaign && 'border-primary/60 ring-1 ring-primary/20',
      )}
      onClick={() => onSelect(item)}
    >
      {/* OG image */}
      <div className="h-28 bg-muted overflow-hidden">
        {item.og_image_url ? (
          <img
            src={item.og_image_url}
            alt=""
            className="h-full w-full object-cover transition-transform group-hover:scale-105"
            onError={(e) => { (e.target as HTMLImageElement).style.display = 'none' }}
          />
        ) : (
          <div className="h-full w-full flex items-center justify-center">
            <Rss className="h-8 w-8 text-muted-foreground/40" />
          </div>
        )}
      </div>

      {/* Content */}
      <div className="p-3 space-y-1.5">
        {item.feed_name && (
          <p className="text-[10px] font-medium uppercase tracking-wide text-muted-foreground truncate">
            {item.feed_name}
          </p>
        )}
        <p className="text-xs font-semibold leading-snug line-clamp-2 text-foreground">
          {item.title}
        </p>
        {item.description && (
          <p className="text-[11px] text-muted-foreground line-clamp-2 leading-relaxed">
            {item.description}
          </p>
        )}
        <div className="flex items-center justify-between pt-0.5">
          {item.published_at && (
            <span className="text-[10px] text-muted-foreground">
              {new Date(item.published_at).toLocaleDateString(undefined, { month: 'short', day: 'numeric' })}
            </span>
          )}
          <a
            href={item.url}
            target="_blank"
            rel="noopener noreferrer"
            onClick={(e) => e.stopPropagation()}
            className="ml-auto text-muted-foreground hover:text-foreground"
          >
            <ExternalLink className="h-3 w-3" />
          </a>
        </div>
        {isInCampaign && (
          <Badge variant="secondary" className="text-[10px] px-1.5 py-0 bg-primary/10 text-primary">
            This campaign
          </Badge>
        )}
      </div>
    </div>
  )
}

export function ArticleGallery({ activeCampaignId, onArticleSelect }: ArticleGalleryProps) {
  const { workspaceId } = useWorkspace()
  const [page, setPage] = useState(1)

  const query = useQuery({
    queryKey: ['rss-feed-items', workspaceId, page],
    queryFn: () => rssFeedsApi.listItems(workspaceId, { page, per_page: 20 }),
    enabled: !!workspaceId,
  })

  const items = query.data?.items ?? []
  const meta = query.data?.meta

  if (query.isLoading) {
    return (
      <div className="flex gap-3 overflow-hidden">
        {Array.from({ length: 4 }).map((_, i) => (
          <div key={i} className="flex-shrink-0 w-56 h-44 rounded-lg border bg-muted animate-pulse" />
        ))}
      </div>
    )
  }

  if (!items.length) return null

  return (
    <div className="space-y-2">
      <div className="flex items-center justify-between">
        <p className="text-sm font-medium text-muted-foreground flex items-center gap-1.5">
          <Rss className="h-3.5 w-3.5" />
          Latest Articles
        </p>
        {meta && meta.total_pages > 1 && (
          <div className="flex items-center gap-1">
            <Button
              variant="ghost"
              size="icon"
              className="h-6 w-6"
              disabled={page === 1}
              onClick={() => setPage((p) => p - 1)}
            >
              <ChevronLeft className="h-3.5 w-3.5" />
            </Button>
            <span className="text-xs text-muted-foreground">{page} / {meta.total_pages}</span>
            <Button
              variant="ghost"
              size="icon"
              className="h-6 w-6"
              disabled={page === meta.total_pages}
              onClick={() => setPage((p) => p + 1)}
            >
              <ChevronRight className="h-3.5 w-3.5" />
            </Button>
          </div>
        )}
      </div>
      <div className="flex gap-3 overflow-x-auto pb-2 scrollbar-thin">
        {items.map((item) => (
          <ArticleCard
            key={item.id}
            item={item}
            activeCampaignId={activeCampaignId}
            onSelect={onArticleSelect}
          />
        ))}
      </div>
    </div>
  )
}
