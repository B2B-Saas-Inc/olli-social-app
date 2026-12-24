import { useEffect, useRef, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { ScissorsIcon } from '@olli-social/icons/react'
import { feedApi, type FeedItem, type FeedSourceFilter } from '@/api/feed'
import { SideColumnLayout, SideColumnToggle } from '@/components/layout/SideColumn'
import { PostPreviewDialog } from '@/components/social/PostPreviewDialog'
import { Button } from '@/components/ui/button'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { useRole } from '@/hooks/useRole'
import { useTrack } from '@/hooks/useTrack'
import { useWorkspace } from '@/hooks/useWorkspace'
import { cn } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { ClipForm } from './ClipForm'
import { FeedCard } from './FeedCard'
import { FeedSide } from './FeedSide'
import { WeeklyPlanCard } from './WeeklyPlanCard'

const WORDS = ['No', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten']
// A count that starts a sentence: a word up to ten, then the figure.
const counted = (n: number) => (n <= 10 ? WORDS[n] : n.toLocaleString())

// The page's state sentence (spec 6.2).
export function stateSentence(approved: number, pending: number, isAdmin: boolean) {
  const first =
    approved === 1 ? 'One item is approved to share.' : `${counted(approved)} items are approved to share.`
  if (pending === 0) return first
  if (isAdmin) {
    return `${first} ${pending === 1 ? 'One is' : `${counted(pending)} are`} waiting for your approval.`
  }
  return `${first} ${pending === 1 ? 'One of your clips is' : `${counted(pending)} of your clips are`} waiting for an admin.`
}

const FILTERS: { value: 'all' | FeedSourceFilter; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'team', label: 'Team posts' },
  { value: 'rss', label: 'RSS feeds' },
  { value: 'clip', label: 'Clipped' },
]

function Grid({ children }: { children: React.ReactNode }) {
  return (
    <div className="grid gap-5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(min(100%, var(--olli-size-media-card-min, 280px)), 1fr))' }}>
      {children}
    </div>
  )
}

function Empty({ children }: { children: React.ReactNode }) {
  return <p className="rounded-lg border border-dashed border-border-default p-8 text-center text-text-secondary">{children}</p>
}

export default function FeedPage() {
  const { workspaceId } = useWorkspace()
  const { isAdmin } = useRole()
  const track = useTrack()
  const queryClient = useQueryClient()
  const [searchParams, setSearchParams] = useSearchParams()
  const tab = searchParams.get('tab') === 'approvals' ? 'approvals' : 'feed'
  // A link to one item (/feed?item=), as the extension and notifications give.
  const linkedId = searchParams.get('item')
  const shownLink = useRef<string | null>(null)
  const [filter, setFilter] = useState<'all' | FeedSourceFilter>('all')
  const [previewing, setPreviewing] = useState<FeedItem | null>(null)
  const [clipping, setClipping] = useState(false)
  const [announcement, setAnnouncement] = useState('')

  const source = filter === 'all' ? undefined : filter
  const approved = useQuery({
    queryKey: ['feed', workspaceId, 'approved', source],
    queryFn: () => feedApi.list(workspaceId!, { status: 'approved', source }),
    enabled: !!workspaceId,
  })
  const pending = useQuery({
    queryKey: ['feed', workspaceId, 'pending'],
    queryFn: () => feedApi.list(workspaceId!, { status: 'pending' }),
    enabled: !!workspaceId,
  })
  const counts = approved.data?.counts ?? pending.data?.counts

  // Bring the linked card into view once its list has loaded, on the tab it
  // is on now: an item approved since the link was made has left Approvals.
  useEffect(() => {
    if (!linkedId || shownLink.current === linkedId || !approved.data || !pending.data) return
    const inFeed = approved.data.items.some((item) => item.id === linkedId)
    const waiting = pending.data.items.some((item) => item.id === linkedId)
    if (!inFeed && !waiting) return
    const home = inFeed ? 'feed' : 'approvals'
    if (home !== tab) {
      setSearchParams(home === 'approvals' ? { tab: 'approvals', item: linkedId } : { item: linkedId }, { replace: true })
      return
    }
    shownLink.current = linkedId
    const card = document.getElementById(`feed-card-${linkedId}`)
    const smooth = !window.matchMedia('(prefers-reduced-motion: reduce)').matches
    card?.scrollIntoView({ block: 'center', behavior: smooth ? 'smooth' : 'auto' })
    card?.focus({ preventScroll: true })
  }, [linkedId, tab, approved.data, pending.data, setSearchParams])

  const refresh = () => queryClient.invalidateQueries({ queryKey: ['feed', workspaceId] })

  const act = useMutation({
    mutationFn: ({ item, action }: { item: FeedItem; action: 'approve' | 'dismiss' | 'pin' | 'unpin' }) =>
      feedApi.act(workspaceId!, item.id, action),
    onSuccess: (_item, { action }) => {
      if (action === 'approve' || action === 'dismiss') {
        setAnnouncement(action === 'approve' ? 'Approved. It is in the feed now.' : 'Dismissed.')
      } else {
        setAnnouncement(action === 'pin' ? 'Pinned to the dashboard.' : 'Unpinned.')
      }
      refresh()
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'That did not work. Try again.')),
  })

  // feed_item_clipped, _approved and _dismissed are sent by the API, which sees
  // every origin (app, extension, MCP, Avatar); sending them here too counted
  // the app's twice.
  const onClipped = (item: FeedItem) => {
    setAnnouncement(
      item.status === 'approved'
        ? 'Clipped. It is in Approved to share.'
        : 'Clipped and sent to an admin. You will see it here once it is approved.',
    )
    refresh()
  }

  const cardProps = {
    workspaceId: workspaceId ?? '',
    isAdmin,
    onPreview: setPreviewing,
    onAction: (item: FeedItem, action: 'approve' | 'dismiss' | 'pin' | 'unpin') => act.mutate({ item, action }),
    onUse: (item: FeedItem, action: 'reshare' | 'write_post') =>
      track('feed_item_used', { action, source_type: item.source_type }),
  }

  const pendingCount = counts?.pending ?? 0
  const approvalsLabel = isAdmin ? 'Approvals' : 'Your clips'

  return (
    <div className="space-y-8">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-3xl font-semibold text-text-primary">Feed</h1>
          <p className="mt-1 text-text-secondary">
            {counts ? stateSentence(counts.approved, counts.pending, isAdmin) : 'What the team is cleared to share.'}
          </p>
        </div>
        <div className="flex items-center gap-2">
          <SideColumnToggle page="feed" />
          <Button onClick={() => setClipping(true)} aria-expanded={clipping}>
            <ScissorsIcon size={16} aria-hidden /> Clip content
          </Button>
        </div>
      </header>

      <p role="status" aria-live="polite" className="sr-only">{announcement}</p>

      <SideColumnLayout page="feed" sideLabel="Sources and approval settings" side={
        <FeedSide workspaceId={workspaceId ?? ''} counts={counts} isAdmin={isAdmin} />
      }>
        <div className="flex flex-col gap-6">
          {clipping && workspaceId && (
            <ClipForm workspaceId={workspaceId} isAdmin={isAdmin} onClipped={onClipped} onCancel={() => setClipping(false)} />
          )}

          {workspaceId && <WeeklyPlanCard workspaceId={workspaceId} />}

          <Tabs
            value={tab}
            onValueChange={(value) => setSearchParams(value === 'approvals' ? { tab: 'approvals' } : {}, { replace: true })}
          >
            <TabsList className="h-auto w-full justify-start gap-6 rounded-none border-b border-border-subtle bg-transparent p-0">
              <TabsTrigger
                value="feed"
                className="rounded-none border-b-2 border-transparent px-0 pb-3 data-[state=active]:border-fill-brand data-[state=active]:bg-transparent data-[state=active]:shadow-none"
              >
                Feed
              </TabsTrigger>
              <TabsTrigger
                value="approvals"
                className="gap-2 rounded-none border-b-2 border-transparent px-0 pb-3 data-[state=active]:border-fill-brand data-[state=active]:bg-transparent data-[state=active]:shadow-none"
              >
                {approvalsLabel}
                {pendingCount > 0 && (
                  <span className="rounded-full bg-fill-brand-subtle px-2 text-xs font-medium text-text-primary">
                    {pendingCount}
                    <span className="sr-only"> waiting</span>
                  </span>
                )}
              </TabsTrigger>
            </TabsList>

            <TabsContent value="feed" className="mt-6 flex flex-col gap-5">
              <div role="group" aria-label="Show items from" className="inline-flex w-fit rounded-md bg-surface-muted p-1">
                {FILTERS.map((option) => (
                  <button
                    key={option.value}
                    type="button"
                    aria-pressed={filter === option.value}
                    onClick={() => setFilter(option.value)}
                    className={cn(
                      'rounded px-3 py-1.5 text-sm text-text-secondary transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
                      filter === option.value && 'bg-surface-raised font-medium text-text-primary shadow-sm',
                    )}
                  >
                    {option.label}
                  </button>
                ))}
              </div>

              {approved.isLoading ? (
                <p className="text-text-tertiary">Loading the feed…</p>
              ) : approved.isError ? (
                <Empty>{apiErrorMessage(approved.error, 'The feed could not be loaded.')}</Empty>
              ) : approved.data?.items.length ? (
                <Grid>
                  {approved.data.items.map((item) => (
                    <FeedCard key={item.id} item={item} highlighted={item.id === linkedId} busy={act.isPending} {...cardProps} />
                  ))}
                </Grid>
              ) : (
                <Empty>
                  {filter === 'all'
                    ? 'Nothing is approved to share yet. Clip a link, or connect an RSS feed.'
                    : 'Nothing from this source yet.'}
                </Empty>
              )}
            </TabsContent>

            <TabsContent value="approvals" className="mt-6 flex flex-col gap-5">
              <p className="text-text-secondary">
                {isAdmin
                  ? 'Approve to add an item to the feed. Dismiss removes it for everyone.'
                  : 'Your clips that are waiting for an admin. You will see them in the feed once they are approved.'}
              </p>
              {pending.isLoading ? (
                <p className="text-text-tertiary">Loading…</p>
              ) : pending.data?.items.length ? (
                <Grid>
                  {pending.data.items.map((item) => (
                    <FeedCard key={item.id} item={item} reviewing highlighted={item.id === linkedId} busy={act.isPending} {...cardProps} />
                  ))}
                </Grid>
              ) : (
                <Empty>{isAdmin ? 'Nothing is waiting for approval.' : 'None of your clips are waiting.'}</Empty>
              )}
            </TabsContent>
          </Tabs>
        </div>
      </SideColumnLayout>

      <PostPreviewDialog
        workspaceId={workspaceId ?? ''}
        onClose={() => setPreviewing(null)}
        posts={previewing?.calendar_event_id ? [{
          id: previewing.calendar_event_id,
          platform: previewing.platform ?? '',
          url: previewing.url.startsWith('http') ? previewing.url : null,
          text: previewing.body_text ?? previewing.title ?? '',
          published_at: previewing.published_at,
          posted_by: previewing.posted_by,
          feed_item_id: previewing.image_path ? previewing.id : null,
        }] : []}
      />
    </div>
  )
}
