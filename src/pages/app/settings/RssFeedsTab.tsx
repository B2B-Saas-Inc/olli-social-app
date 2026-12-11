import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { z } from 'zod'
import { zodResolver } from '@hookform/resolvers/zod'
import toast from 'react-hot-toast'
import { Plus, Trash2, RefreshCw, Rss, AlertCircle, CheckCircle2, Clock, Loader2 } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { rssFeedsApi } from '@/api/rssFeeds'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Badge } from '@/components/ui/badge'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { formatDate } from '@/lib/utils'
import type { RssFeed } from '@/types'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

const feedSchema = z.object({
  url: z.string().url('Must be a valid URL'),
  name: z.string().max(100).optional(),
})
type FeedForm = z.infer<typeof feedSchema>

function SyncStatusBadge({ feed }: { feed: RssFeed }) {
  switch (feed.sync_status) {
    case 'success':
      return (
        <Badge variant="secondary" className="bg-status-positive-subtle text-status-positive-text gap-1">
          <CheckCircle2 className="h-3 w-3" /> Synced
        </Badge>
      )
    case 'error':
      return (
        <Badge variant="destructive" className="gap-1">
          <AlertCircle className="h-3 w-3" /> Error
        </Badge>
      )
    case 'syncing':
    case 'pending':
      return (
        <Badge variant="secondary" className="gap-1">
          <Loader2 className="h-3 w-3 animate-spin" /> Syncing
        </Badge>
      )
    default:
      return (
        <Badge variant="outline" className="gap-1 text-muted-foreground">
          <Clock className="h-3 w-3" /> Idle
        </Badge>
      )
  }
}

export function RssFeedsTab() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [dialogOpen, setDialogOpen] = useState(false)
  const [deleteId, setDeleteId] = useState<string | null>(null)
  const [syncingId, setSyncingId] = useState<string | null>(null)

  const feedsQuery = useQuery({
    queryKey: ['rss-feeds', workspaceId],
    queryFn: () => rssFeedsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const form = useForm<FeedForm>({
    resolver: zodResolver(feedSchema),
    defaultValues: { url: '', name: '' },
  })

  const createMutation = useMutation({
    mutationFn: (data: FeedForm) =>
      rssFeedsApi.create(workspaceId, { url: data.url, name: data.name || undefined }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['rss-feeds', workspaceId] })
      toast.success('RSS feed added')
      setDialogOpen(false)
      form.reset()
    },
    onError: (err: { response?: { data?: { error?: { message?: string } } } }) => {
      toast.error(err.response?.data?.error?.message ?? 'Failed to add feed')
    },
  })

  const deleteMutation = useMutation({
    mutationFn: (id: string) => rssFeedsApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['rss-feeds', workspaceId] })
      toast.success('Feed removed')
      setDeleteId(null)
    },
    onError: () => toast.error('Failed to remove feed'),
  })

  const handleSync = async (feed: RssFeed) => {
    setSyncingId(feed.id)
    try {
      await rssFeedsApi.sync(workspaceId, feed.id)
      toast.success('Sync started')
      // Refetch after a short delay so status updates
      setTimeout(() => {
        queryClient.invalidateQueries({ queryKey: ['rss-feeds', workspaceId] })
        setSyncingId(null)
      }, 2000)
    } catch {
      toast.error('Sync failed')
      setSyncingId(null)
    }
  }

  const feeds = feedsQuery.data ?? []

  if (feedsQuery.isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-4">
      <Card>
        <CardHeader className="flex flex-row items-center justify-between">
          <div>
            <CardTitle>RSS Feeds</CardTitle>
            <p className="text-sm text-muted-foreground mt-1">
              Add RSS/Atom feeds to surface articles in your compose view and as library assets. Feeds sync hourly.
            </p>
          </div>
          <RequireAdmin>
            <Button size="sm" onClick={() => setDialogOpen(true)}>
              <Plus className="mr-2 h-4 w-4" /> Add Feed
            </Button>
          </RequireAdmin>
        </CardHeader>
        <CardContent>
          {feeds.length === 0 ? (
            <div className="flex flex-col items-center justify-center py-12 text-center gap-3">
              <div className="flex h-12 w-12 items-center justify-center rounded-full bg-muted">
                <Rss className="h-6 w-6 text-muted-foreground" />
              </div>
              <div>
                <p className="font-medium">No feeds yet</p>
                <p className="text-sm text-muted-foreground">Add an RSS or Atom feed URL to get started</p>
              </div>
              <RequireAdmin>
                <Button size="sm" onClick={() => setDialogOpen(true)}>
                  <Plus className="mr-2 h-4 w-4" /> Add Feed
                </Button>
              </RequireAdmin>
            </div>
          ) : (
            <div className="space-y-3">
              {feeds.map((feed) => (
                <div
                  key={feed.id}
                  className="flex items-start justify-between gap-4 rounded-lg border p-4"
                >
                  <div className="flex items-start gap-3 min-w-0">
                    <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-md bg-muted">
                      <Rss className="h-4 w-4 text-muted-foreground" />
                    </div>
                    <div className="min-w-0">
                      <p className="font-medium truncate">{feed.name}</p>
                      <p className="text-xs text-muted-foreground truncate">{feed.url}</p>
                      <div className="mt-1.5 flex items-center gap-2 flex-wrap">
                        <SyncStatusBadge feed={feed} />
                        {feed.last_synced_at && (
                          <span className="text-xs text-muted-foreground">
                            Last synced {formatDate(feed.last_synced_at)}
                          </span>
                        )}
                      </div>
                      {feed.sync_status === 'error' && feed.error_message && (
                        <p className="mt-1 text-xs text-destructive">{feed.error_message}</p>
                      )}
                    </div>
                  </div>
                  <div className="flex items-center gap-1 shrink-0">
                    <Button
                      variant="outline"
                      size="sm"
                      onClick={() => handleSync(feed)}
                      disabled={syncingId === feed.id || feed.sync_status === 'syncing'}
                    >
                      <RefreshCw className={`mr-1.5 h-3.5 w-3.5 ${syncingId === feed.id ? 'animate-spin' : ''}`} />
                      Sync
                    </Button>
                    <RequireAdmin>
                      <Button
                        variant="ghost"
                        size="icon"
                        className="h-9 w-9 hover:text-destructive"
                        onClick={() => setDeleteId(feed.id)}
                      >
                        <Trash2 className="h-4 w-4" />
                      </Button>
                    </RequireAdmin>
                  </div>
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>

      {/* Add Feed Dialog */}
      <Dialog open={dialogOpen} onOpenChange={(open) => { setDialogOpen(open); if (!open) form.reset() }}>
        <DialogContent className="max-w-md">
          <DialogHeader>
            <DialogTitle>Add RSS Feed</DialogTitle>
          </DialogHeader>
          <form onSubmit={form.handleSubmit((d) => createMutation.mutate(d))} className="space-y-4">
            <div className="space-y-2">
              <Label>Feed URL</Label>
              <Input
                placeholder="https://example.com/feed.xml"
                {...form.register('url')}
              />
              {form.formState.errors.url && (
                <p className="text-sm text-destructive">{form.formState.errors.url.message}</p>
              )}
            </div>
            <div className="space-y-2">
              <Label>Name <span className="text-muted-foreground">(optional)</span></Label>
              <Input
                placeholder="Auto-detected from feed if left blank"
                {...form.register('name')}
              />
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => { setDialogOpen(false); form.reset() }}>
                Cancel
              </Button>
              <Button type="submit" disabled={createMutation.isPending}>
                {createMutation.isPending ? 'Adding...' : 'Add Feed'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      {/* Confirm delete */}
      <ConfirmDialog
        open={!!deleteId}
        onOpenChange={() => setDeleteId(null)}
        title="Remove Feed"
        description="This will remove the feed and all its articles from your workspace. This cannot be undone."
        confirmLabel="Remove"
        onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}
