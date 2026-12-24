import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { ExternalLink } from 'lucide-react'
import { postPreviewsApi } from '@/api/postPreviews'
import { NetworkLogo } from '@/components/social/NetworkLogo'
import { PostPreview, type PostPreviewData } from '@/components/social/PostPreview'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Skeleton } from '@/components/ui/skeleton'
import { useFeedPicture } from '@/hooks/useFeedPicture'
import { networkName } from '@/lib/social'
import { cn, formatDate } from '@/lib/utils'
import type { PostedBy } from '@/types'

/** A published post that a list can open. */
export interface PreviewablePost {
  /** The calendar event's id. */
  id: string
  platform: string
  url?: string | null
  text: string
  published_at?: string | null
  posted_by?: PostedBy | null
  /** The Feed item holding the post's picture, when the post has no file of its own. */
  feed_item_id?: string | null
}

interface Props {
  workspaceId: string
  /** The same post on each network it went to. None: closed. */
  posts: PreviewablePost[]
  onClose: () => void
}

/** A published post as its network shows it, with a link to the live one. */
export function PostPreviewDialog({ workspaceId, posts, onClose }: Props) {
  return (
    <Dialog open={posts.length > 0} onOpenChange={(open) => { if (!open) onClose() }}>
      <DialogContent className="max-h-[90vh] overflow-y-auto">
        {posts.length > 0 && <Body key={posts.map((post) => post.id).join()} workspaceId={workspaceId} posts={posts} />}
      </DialogContent>
    </Dialog>
  )
}

function Body({ workspaceId, posts }: { workspaceId: string; posts: PreviewablePost[] }) {
  const [chosen, setChosen] = useState(posts[0]!.id)
  const post = posts.find((p) => p.id === chosen) ?? posts[0]!
  const query = useQuery({
    queryKey: ['calendar_events', workspaceId, 'preview', post.id],
    queryFn: () => postPreviewsApi.get(workspaceId, post.id),
    staleTime: 60_000,
    retry: false,
  })
  const picture = useFeedPicture(workspaceId, query.data?.media.length ? null : post.feed_item_id)
  const loaded: PostPreviewData = query.data ?? { platform: post.platform, content: post.text, account: null, media: [] }
  const preview: PostPreviewData = {
    ...loaded,
    account: loaded.account ?? (post.posted_by ? { ...post.posted_by, platform: post.platform } : null),
    media: loaded.media.length || !picture ? loaded.media : [{ kind: 'image', url: picture }],
  }
  const at = preview.published_at ?? post.published_at
  const network = networkName(post.platform)

  return (
    <>
      <DialogHeader>
        <DialogTitle>Post on {network}</DialogTitle>
        <DialogDescription>{at ? `Published ${formatDate(at, 'EEE, MMM d, yyyy')}` : 'Published'}</DialogDescription>
      </DialogHeader>
      {posts.length > 1 && (
        <div role="group" aria-label="Network to preview" className="flex flex-wrap gap-1.5">
          {posts.map((p) => (
            <button key={p.id} type="button" aria-pressed={p.id === post.id} aria-label={networkName(p.platform)} title={networkName(p.platform)}
              onClick={() => setChosen(p.id)}
              className={cn('inline-flex h-9 w-9 items-center justify-center rounded-full border focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
                p.id === post.id ? 'border-fill-brand bg-fill-selected' : 'border-border-subtle bg-surface-raised hover:bg-fill-ghost-neutral-hover')}>
              <NetworkLogo platform={p.platform} />
            </button>
          ))}
        </div>
      )}
      {query.isLoading ? (
        <div className="space-y-3 rounded-lg border border-border-subtle p-4" aria-busy="true" aria-label="Loading the preview">
          <div className="flex items-center gap-3"><Skeleton className="h-10 w-10 rounded-full" /><Skeleton className="h-4 w-40" /></div>
          <Skeleton className="h-16 w-full" />
        </div>
      ) : <PostPreview preview={preview} timeLabel={at ? formatDate(at, 'MMM d') : undefined} />}
      {query.isError && <p className="text-sm text-text-secondary">The full preview could not be loaded, so this shows the text only.</p>}
      {post.url ? (
        <Button asChild>
          <a href={post.url} target="_blank" rel="noreferrer noopener">
            View live on {network} <ExternalLink className="ml-2 h-4 w-4" aria-hidden /><span className="sr-only"> (opens in a new tab)</span>
          </a>
        </Button>
      ) : <p className="text-sm text-text-secondary">{network} has not given Olli a link to this post.</p>}
    </>
  )
}
