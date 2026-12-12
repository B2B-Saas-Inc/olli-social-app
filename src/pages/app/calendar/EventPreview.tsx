import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Check, Copy, Link2, Link2Off } from 'lucide-react'
import toast from 'react-hot-toast'
import { postPreviewsApi } from '@/api/postPreviews'
import { PostPreview, type PostPreviewData } from '@/components/social/PostPreview'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Skeleton } from '@/components/ui/skeleton'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { useTrack } from '@/hooks/useTrack'
import { formatDate } from '@/lib/utils'
import type { CalendarEvent } from '@/types'
import { apiErrorMessage } from '@/utils/apiError'
import { isAxiosError } from 'axios'

/** What the event shows while its full preview loads, or if the preview cannot be read. */
function fromEvent(event: CalendarEvent): PostPreviewData {
  return {
    platform: event.social_account?.platform ?? event.platform,
    status: event.status,
    scheduled_for: event.scheduled_for,
    published_at: null,
    content: event.content ?? '',
    thread_replies: event.thread_replies ?? [],
    external_post_url: event.external_post_url,
    account: event.social_account
      ? { name: event.social_account.name, handle: event.social_account.handle, avatar_url: event.social_account.avatar_url, account_type: event.social_account.account_type, platform: event.social_account.platform }
      : null,
    media: [],
    link_preview: null,
  }
}

/** The post as its network will show it, with images, video, carousel or link card. */
export function EventPreviewPane({ workspaceId, event }: { workspaceId: string; event: CalendarEvent }) {
  const query = useQuery({
    queryKey: ['calendar_events', workspaceId, 'preview', event.id, event.updated_at],
    queryFn: () => postPreviewsApi.get(workspaceId, event.id),
    staleTime: 60_000,
  })
  const preview = query.data ?? fromEvent(event)
  const at = preview.published_at ?? preview.scheduled_for ?? event.scheduled_for
  return (
    <div className="space-y-2">
      {query.isLoading ? (
        <div className="space-y-3 rounded-lg border border-border-subtle p-4" aria-busy="true" aria-label="Loading the preview">
          <div className="flex items-center gap-3"><Skeleton className="h-10 w-10 rounded-full" /><Skeleton className="h-4 w-40" /></div>
          <Skeleton className="h-16 w-full" />
          <Skeleton className="aspect-video w-full" />
        </div>
      ) : (
        <PostPreview preview={preview} timeLabel={at ? formatDate(at, 'EEE, MMM d · h:mm a') : undefined} />
      )}
      {query.isError && <p className="text-xs text-text-secondary">Images and link cards could not be loaded, so the preview shows the text only.</p>}
    </div>
  )
}

/**
 * A link that shows this post to anyone, without a login, until it is turned off.
 * Each post has at most one; turning it off makes the old address stop working.
 */
export function ShareLinkControl({ workspaceId, event }: { workspaceId: string; event: CalendarEvent }) {
  const queryClient = useQueryClient()
  const track = useTrack()
  const key = ['calendar_events', workspaceId, 'preview_link', event.id]
  const [copied, setCopied] = useState(false)
  const [confirmRevoke, setConfirmRevoke] = useState(false)
  const link = useQuery({ queryKey: key, queryFn: () => postPreviewsApi.link(workspaceId, event.id), retry: false })
  // Share links are for admins and whoever made the post.
  const notAllowed = isAxiosError(link.error) && link.error.response?.status === 403

  const copy = async (url: string) => {
    try {
      await navigator.clipboard.writeText(url)
      setCopied(true)
      setTimeout(() => setCopied(false), 2000)
    } catch {
      toast.error('The link could not be copied. Select it and copy it yourself.')
    }
  }
  const create = useMutation({
    mutationFn: () => postPreviewsApi.createLink(workspaceId, event.id),
    onSuccess: (created) => {
      queryClient.setQueryData(key, created)
      track('post_preview_link_created', { platform: event.platform })
      void copy(created.url)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The share link was not made.')),
  })
  const revoke = useMutation({
    mutationFn: () => postPreviewsApi.revokeLink(workspaceId, event.id),
    onSuccess: () => {
      queryClient.setQueryData(key, null)
      track('post_preview_link_revoked', { platform: event.platform })
      toast.success('The share link is off. Anyone who opens it now sees nothing.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The share link is still on.')),
  })

  return (
    <section aria-labelledby={`share-${event.id}`} className="space-y-2">
      <h3 id={`share-${event.id}`} className="text-sm font-medium">Share a preview</h3>
      {notAllowed ? (
        <p className="text-xs text-text-secondary">Only an admin or the person who made this post can share a preview of it.</p>
      ) : link.isLoading ? (
        <Skeleton className="h-9 w-full" />
      ) : link.data ? (
        <>
          <div className="flex gap-2">
            <Input readOnly value={link.data.url} aria-label="Share link" className="h-9 text-xs" onFocus={(e) => e.currentTarget.select()} />
            <Button size="sm" variant="outline" className="h-9 shrink-0" onClick={() => copy(link.data!.url)} aria-label="Copy share link">
              {copied ? <Check className="h-4 w-4" /> : <Copy className="h-4 w-4" />}
            </Button>
          </div>
          <p className="text-xs text-text-secondary">Anyone with this link can see the post, without signing in. Nothing else in the workspace is shown.</p>
          <Button size="sm" variant="ghost" className="h-8 px-2 text-text-secondary" onClick={() => setConfirmRevoke(true)} disabled={revoke.isPending}>
            <Link2Off className="mr-1.5 h-4 w-4" /> Turn off link
          </Button>
        </>
      ) : (
        <>
          <p className="text-xs text-text-secondary">Make a link that shows this post to anyone, such as a client or reviewer, without signing in.</p>
          <Button size="sm" variant="outline" onClick={() => create.mutate()} disabled={create.isPending}>
            <Link2 className="mr-1.5 h-4 w-4" /> {create.isPending ? 'Making link…' : 'Create share link'}
          </Button>
        </>
      )}
      {link.isError && !notAllowed && <p className="text-xs text-destructive">{apiErrorMessage(link.error, 'The share link could not be loaded.')}</p>}
      <ConfirmDialog
        open={confirmRevoke}
        onOpenChange={setConfirmRevoke}
        title="Turn off this share link?"
        description="Anyone who has the link will no longer see the post. You can make a new link later; it will have a different address."
        confirmLabel="Turn off link"
        onConfirm={() => { setConfirmRevoke(false); revoke.mutate() }}
      />
    </section>
  )
}
