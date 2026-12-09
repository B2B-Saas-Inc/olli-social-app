import { useState } from 'react'
import { Link } from 'react-router-dom'
import { Loader2, Rss } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { useStudioFeedItems, useStudioFeeds } from '@/hooks/useStudio'
import { formatDate } from '@/lib/studio/feed'
import type { FeedFill } from '@/lib/studio/feed'
import type { StudioFeedItem } from '@/lib/studio/types'

const ALL_FEEDS = 'all'
const LATEST = 'latest'

interface FeedFillSectionProps {
  workspaceId: string
  /** Fills the bound fields from one item; the page works out the values. */
  onFill: (item: StudioFeedItem) => void
  /** The item the form was last filled from, and what it lacked. */
  filledFrom: { item: StudioFeedItem; missing: FeedFill['missing'] } | null
  onClear: () => void
}

/**
 * Picks an RSS item to fill a template's {{tokens}} from: a feed (or all of
 * them), then the latest item or a chosen one. "Latest item" is looked up
 * again when Fill is pressed, so it is the newest at that moment.
 */
export function FeedFillSection({ workspaceId, onFill, filledFrom, onClear }: FeedFillSectionProps) {
  const [feedId, setFeedId] = useState<string>(ALL_FEEDS)
  const [itemId, setItemId] = useState<string>(LATEST)
  const feeds = useStudioFeeds(workspaceId, true)
  const items = useStudioFeedItems(workspaceId, feedId === ALL_FEEDS ? null : feedId, true)

  const feedList = feeds.data ?? []
  const itemList = items.data ?? []
  const noFeeds = feeds.isSuccess && feedList.length === 0

  async function fill() {
    if (itemId !== LATEST) {
      const item = itemList.find((i) => i.id === itemId)
      if (item) onFill(item)
      return
    }
    const fresh = await items.refetch()
    const latest = fresh.data?.[0]
    if (latest) onFill(latest)
  }

  return (
    <section className="rounded-lg border bg-muted/30 p-4" aria-labelledby="studio-feed-heading">
      <h3 id="studio-feed-heading" className="flex items-center gap-1.5 text-sm font-medium">
        <Rss className="h-4 w-4 text-primary" /> Fill from an RSS feed
      </h3>
      {noFeeds ? (
        <p className="mt-1 text-xs text-muted-foreground">
          No feeds yet. An admin can add one under <Link className="underline" to="/settings?tab=rss-feeds">Settings → RSS Feeds</Link>.
        </p>
      ) : (
        <>
          <p className="mt-1 text-xs text-muted-foreground">
            Puts the item's title, picture and other fields into this template's feed layers. No AI request.
          </p>
          <div className="mt-3 grid grid-cols-2 gap-2">
            <div className="space-y-1">
              <Label htmlFor="studio-feed" className="text-xs text-muted-foreground">Feed</Label>
              <Select value={feedId} onValueChange={(v) => { setFeedId(v); setItemId(LATEST) }}>
                <SelectTrigger id="studio-feed" className="h-8 px-2 text-sm"><SelectValue /></SelectTrigger>
                <SelectContent>
                  <SelectItem value={ALL_FEEDS}>All feeds</SelectItem>
                  {feedList.map((feed) => (
                    <SelectItem key={feed.id} value={feed.id}>{feed.name || feed.url}</SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
            <div className="space-y-1">
              <Label htmlFor="studio-feed-item" className="text-xs text-muted-foreground">Item</Label>
              <Select value={itemId} onValueChange={setItemId}>
                <SelectTrigger id="studio-feed-item" className="h-8 px-2 text-sm"><SelectValue /></SelectTrigger>
                <SelectContent className="max-w-[22rem]">
                  <SelectItem value={LATEST}>Latest item</SelectItem>
                  {itemList.map((item) => (
                    <SelectItem key={item.id} value={item.id}>
                      <span className="block max-w-[19rem] truncate">
                        {item.title || item.link}
                        {item.published_at && <span className="text-muted-foreground"> · {formatDate(item.published_at)}</span>}
                      </span>
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
          </div>
          <div className="mt-3 flex items-center gap-2">
            <Button type="button" size="sm" onClick={fill} disabled={items.isFetching || (items.isSuccess && itemList.length === 0)}>
              {items.isFetching && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
              Fill in
            </Button>
            {items.isSuccess && itemList.length === 0 && (
              <span className="text-xs text-muted-foreground">This feed has no items yet.</span>
            )}
          </div>
        </>
      )}

      {filledFrom && (
        <div className="mt-3 space-y-1 border-t pt-3 text-xs" aria-live="polite">
          <p>
            Filled from <span className="font-medium">{filledFrom.item.title || filledFrom.item.link}</span>
            {filledFrom.item.feed_name && <span className="text-muted-foreground"> · {filledFrom.item.feed_name}</span>}.
            {' '}Its link goes into the post in Compose.{' '}
            <button type="button" className="underline" onClick={onClear}>Stop using this item</button>
          </p>
          {filledFrom.missing.map((m) => (
            <p key={m.key} className="text-amber-800">
              No {m.tokens.map((t) => `{{${t}}}`).join(', ') || 'value'} in this item: {m.label}{' '}
              {m.shows === 'hidden' ? 'is hidden.' : m.shows === 'rest' ? 'shows the rest without it.' : 'keeps the template’s own content.'}
            </p>
          ))}
        </div>
      )}
    </section>
  )
}
