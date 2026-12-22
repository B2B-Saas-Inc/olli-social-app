import { useState, useEffect, useRef, useCallback } from 'react'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { AlertCircle, Link, Loader2 } from 'lucide-react'
import { ArrowUpRightIcon, BadgeCheckIcon, CheckIcon, PlusIcon, ZapIcon } from '@olli-social/icons/react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { usePostHog } from '@/hooks/usePostHog'
import {
  useAmplificationPost,
  useAmplificationPosts,
  useCreateAmplificationPost,
  useJoinAmplification,
  useLeaveAmplification,
} from '@/hooks/useAmplification'
import type { AmplificationPost, CreateAmplificationPostInput, OgPreview } from '@/api/amplification'
import { amplificationApi } from '@/api/amplification'
import { parseSocialUrl } from '@/lib/socialUrlParser'
import { metricEntries, networkName, verificationLabel } from '@/lib/amplification'
import { NETWORK_ICONS, OneClickActions } from '@/components/amplification/OneClickActions'
import { amplificationSentence } from '@/utils/tabSentences'
import { PageHeader } from '@/components/shared/PageHeader'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Textarea } from '@/components/ui/textarea'
import { Label } from '@/components/ui/label'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter,
} from '@/components/ui/dialog'
import { cn, formatRelative, formatNumber, getInitials, platformColor } from '@/lib/utils'

const PLATFORM_ICONS = NETWORK_ICONS

const METRIC_LABEL = { impressions: 'reach', likes: 'likes', comments: 'comments', shares: 'shares' } as const

type Filter = 'all' | 'mine' | 'joined'

const FILTERS: { value: Filter; label: string; empty: string }[] = [
  { value: 'all', label: 'All', empty: 'No requests yet. Submit a post and the team can share it from their own accounts.' },
  { value: 'mine', label: 'My submissions', empty: 'You have not submitted a post yet.' },
  { value: 'joined', label: 'Joined', empty: 'You have not joined a request yet.' },
]

const TAB_CLASS =
  'rounded-none border-b-2 border-transparent px-0 pb-3 text-text-secondary data-[state=active]:border-fill-brand data-[state=active]:bg-transparent data-[state=active]:text-text-primary data-[state=active]:shadow-none'

function Figure({ label, value }: { label: string; value: number }) {
  return (
    <div>
      <dt className="text-sm text-text-secondary">{label}</dt>
      <dd className="text-2xl font-semibold tabular-nums text-text-primary">{formatNumber(value)}</dd>
    </div>
  )
}

function ParticipantAvatars({ participants, max = 5 }: {
  participants: AmplificationPost['participants']
  max?: number
}) {
  const visible = participants.slice(0, max)
  const remaining = participants.length - max
  return (
    <div className="flex items-center -space-x-2" aria-hidden>
      {visible.map((p) => (
        <Avatar
          key={p.id}
          title={`${p.display_name || 'Member'}: ${verificationLabel(p.verification)}`}
          className={cn('h-7 w-7 border-2 border-surface-canvas', p.verification === 'verified' && 'border-status-positive-border')}
        >
          <AvatarImage src={p.photo_url || undefined} alt="" />
          <AvatarFallback className="text-[10px]">{getInitials(p.display_name || '?')}</AvatarFallback>
        </Avatar>
      ))}
      {remaining > 0 && (
        <div className="flex h-7 w-7 items-center justify-center rounded-full border-2 border-surface-canvas bg-surface-muted text-[10px] font-medium text-text-secondary">
          +{remaining}
        </div>
      )}
    </div>
  )
}

function whoJoined(post: AmplificationPost): string {
  if (post.participant_count === 0) return 'No participants yet'
  const joined = `${formatNumber(post.participant_count)} joined`
  return post.verified_action_count ? `${joined}, ${formatNumber(post.verified_action_count)} verified` : joined
}

// One request: the post on the left; where it is live and Join on the right (spec 5.6).
function AmplificationRow({
  post,
  workspaceId,
  currentUserId,
  onJoin,
  onLeave,
  joinLoading,
  leaveLoading,
}: {
  post: AmplificationPost
  workspaceId: string
  currentUserId: string | undefined
  onJoin: (postId: string) => void
  onLeave: (postId: string, participantId: string) => void
  joinLoading: boolean
  leaveLoading: boolean
}) {
  const participated = post.current_user_participated
  const participants = post.participants || []
  const currentParticipant = participants.find((p) => p.id === currentUserId)
  const hasOptions = !!post.my_options?.length
  const metrics = metricEntries(post.metrics)
  const links = post.live_links?.length
    ? post.live_links
    : post.post_url ? [{ platform: post.platform, name: null, url: post.post_url }] : []
  const author = post.submitted_by?.display_name || 'A teammate'

  return (
    <li className="grid gap-6 border-b border-border-subtle py-6 md:grid-cols-[minmax(0,1fr)_minmax(0,400px)] md:gap-16">
      <div className="min-w-0">
        {post.content_preview ? (
          <p className="line-clamp-2 text-lg text-text-primary">{post.content_preview}</p>
        ) : (
          <p className="text-lg text-text-primary">A {networkName(post.platform)} post</p>
        )}
        <p className="mt-3 flex flex-wrap items-center gap-2 text-sm text-text-secondary">
          <Avatar className="h-6 w-6 border border-border-subtle">
            <AvatarImage src={post.submitted_by?.photo_url || undefined} alt="" />
            <AvatarFallback className="text-[10px]">{getInitials(author)}</AvatarFallback>
          </Avatar>
          <span>{author} · {formatRelative(post.created_at)}</span>
          {post.target_audience && <span>· For {post.target_audience}</span>}
        </p>
        {metrics.length > 0 && (
          <p className="mt-2 text-sm text-text-secondary">
            {metrics.map(({ key, value }) => `${formatNumber(value)} ${METRIC_LABEL[key]}`).join(' · ')}
          </p>
        )}
      </div>

      <div className="min-w-0">
        {hasOptions ? (
          <OneClickActions postId={post.id} workspaceId={workspaceId} options={post.my_options} actions={post.my_actions} />
        ) : links.length > 0 && (
          <div>
            <h3 className="border-b border-border-default pb-2 text-sm text-text-secondary">Where it is live</h3>
            <ul>
              {links.map((link) => (
                <li key={link.url} className="border-b border-border-subtle">
                  <a
                    href={link.url}
                    target="_blank"
                    rel="noopener noreferrer"
                    className="flex min-h-11 items-center justify-between gap-3 py-2 text-sm hover:bg-surface-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                  >
                    <span className="min-w-0 truncate">
                      <span className="font-medium text-text-primary">{networkName(link.platform)}</span>
                      {link.name && <span className="text-text-secondary"> {link.name}</span>}
                      <span className="sr-only"> (opens in a new tab)</span>
                    </span>
                    <ArrowUpRightIcon className="h-4 w-4 shrink-0 text-text-secondary" aria-hidden />
                  </a>
                </li>
              ))}
            </ul>
          </div>
        )}

        <div className="mt-5 flex flex-wrap items-center gap-x-4 gap-y-2">
          {participated ? (
            <>
              <span className="flex items-center gap-1.5 text-sm font-medium text-status-positive-text">
                {currentParticipant?.verification === 'verified'
                  ? <BadgeCheckIcon className="h-4 w-4" aria-hidden />
                  : <CheckIcon className="h-4 w-4" aria-hidden />}
                {verificationLabel(currentParticipant?.verification)}
              </span>
              <Button
                variant="ghost"
                size="sm"
                className="text-text-secondary"
                disabled={leaveLoading || !currentParticipant}
                onClick={() => currentParticipant && onLeave(post.id, currentParticipant.id)}
              >
                Leave
              </Button>
            </>
          ) : (
            <Button variant="outline" disabled={joinLoading} onClick={() => onJoin(post.id)}>
              <ZapIcon className="mr-1.5 h-4 w-4" aria-hidden />
              Join amplification
            </Button>
          )}
          {participants.length > 0 && <ParticipantAvatars participants={participants} />}
          <span className="text-sm text-text-secondary">{whoJoined(post)}</span>
        </div>
      </div>
    </li>
  )
}

function OgPreviewCard({ preview }: { preview: OgPreview }) {
  return (
    <div className="overflow-hidden rounded-lg border border-border-subtle bg-surface-muted">
      {preview.image_url && (
        <img
          src={preview.image_url}
          alt=""
          className="w-full h-32 object-cover"
          onError={(e) => { (e.target as HTMLImageElement).style.display = 'none' }}
        />
      )}
      <div className="p-3 space-y-1">
        {preview.title && (
          <p className="text-sm font-medium line-clamp-2">{preview.title}</p>
        )}
        {preview.description && (
          <p className="text-xs text-muted-foreground line-clamp-2">{preview.description}</p>
        )}
        {preview.url && (
          <p className="text-xs text-muted-foreground truncate">{preview.url}</p>
        )}
      </div>
    </div>
  )
}

function SubmitAmplificationModal({
  open,
  onOpenChange,
  onSubmit,
  loading,
  workspaceId,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  onSubmit: (data: CreateAmplificationPostInput) => void
  loading: boolean
  workspaceId: string
}) {
  const [postUrl, setPostUrl] = useState('')
  const [contentPreview, setContentPreview] = useState('')
  const [parsed, setParsed] = useState<{ platform: string; postId: string } | null>(null)
  const [urlError, setUrlError] = useState('')
  const [ogPreview, setOgPreview] = useState<OgPreview | null>(null)
  const [previewLoading, setPreviewLoading] = useState(false)
  const debounceRef = useRef<ReturnType<typeof setTimeout> | null>(null)

  const resetForm = useCallback(() => {
    setPostUrl('')
    setContentPreview('')
    setParsed(null)
    setUrlError('')
    setOgPreview(null)
    setPreviewLoading(false)
  }, [])

  useEffect(() => {
    if (!open) resetForm()
  }, [open, resetForm])

  const handleUrlChange = (url: string) => {
    setPostUrl(url)
    setUrlError('')
    setOgPreview(null)

    if (!url.trim()) {
      setParsed(null)
      return
    }

    const result = parseSocialUrl(url)
    setParsed(result)

    if (!result) {
      setUrlError('Unsupported URL. Paste a LinkedIn, X, Threads, Bluesky, Facebook, Instagram or Reddit post link.')
      return
    }

    if (debounceRef.current) clearTimeout(debounceRef.current)
    debounceRef.current = setTimeout(async () => {
      setPreviewLoading(true)
      try {
        const preview = await amplificationApi.fetchPreview(workspaceId, url)
        setOgPreview(preview)
      } catch {
        // Preview fetch is optional — don't block submission
      } finally {
        setPreviewLoading(false)
      }
    }, 600)
  }

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    if (!parsed) return
    onSubmit({
      original_post_id: parsed.postId,
      platform: parsed.platform,
      post_url: postUrl,
      content_preview: contentPreview || undefined,
    })
  }

  const PlatformIcon = parsed ? PLATFORM_ICONS[parsed.platform] : null

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-[500px] max-h-[85vh] flex flex-col">
        <DialogHeader>
          <DialogTitle>Submit a post for amplification</DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="flex flex-col gap-4 overflow-y-auto min-h-0 -mx-6 px-6">
          <div className="space-y-2">
            <Label htmlFor="amp-url">Post URL</Label>
            <div className="relative">
              <Link className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
              <Input
                id="amp-url"
                placeholder="Paste a link to a post"
                value={postUrl}
                onChange={(e) => handleUrlChange(e.target.value)}
                className="pl-9"
                autoFocus
              />
            </div>
            {urlError && (
              <div className="flex items-center gap-1.5 text-sm text-status-negative-text">
                <AlertCircle className="h-3.5 w-3.5 shrink-0" />
                <span>{urlError}</span>
              </div>
            )}
          </div>

          {parsed && (
            <div className="flex items-center gap-2">
              <Badge variant="secondary" className={platformColor(parsed.platform)}>
                {PlatformIcon && <PlatformIcon className="h-3 w-3 mr-1" />}
                {networkName(parsed.platform)}
              </Badge>
              <Badge variant="outline" className="font-mono text-xs">
                ID: {parsed.postId.length > 20 ? `${parsed.postId.slice(0, 20)}...` : parsed.postId}
              </Badge>
            </div>
          )}

          {previewLoading && (
            <div className="flex items-center gap-2 text-sm text-muted-foreground py-2">
              <Loader2 className="h-4 w-4 animate-spin" />
              Fetching a preview…
            </div>
          )}

          {ogPreview && !previewLoading && <OgPreviewCard preview={ogPreview} />}

          <div className="space-y-2">
            <Label htmlFor="amp-preview">
              Suggested message
              <span className="ml-1 text-xs text-muted-foreground">(optional)</span>
            </Label>
            <Textarea
              id="amp-preview"
              placeholder="What teammates could say when they share it"
              value={contentPreview}
              onChange={(e) => {
                if (e.target.value.length <= 280) {
                  setContentPreview(e.target.value)
                }
              }}
              rows={3}
              maxLength={280}
            />
            {contentPreview.length > 0 && (
              <p className="text-xs text-muted-foreground text-right">{contentPreview.length}/280</p>
            )}
          </div>

          <DialogFooter className="pt-2 pb-1">
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              Cancel
            </Button>
            <Button type="submit" disabled={!parsed || loading}>
              {loading ? 'Submitting…' : 'Submit post'}
            </Button>
          </DialogFooter>
        </form>
      </DialogContent>
    </Dialog>
  )
}

export default function AmplificationPage() {
  const { workspaceId } = useWorkspace()
  const currentUser = useAuthStore((s) => s.user)
  const { track } = usePostHog()
  const [filter, setFilter] = useState<Filter>('all')
  const [modalOpen, setModalOpen] = useState(false)

  // A request opens from /amplification/:postId, or from ?id= in older links.
  const params = useParams()
  const [searchParams] = useSearchParams()
  const postId = params.postId ?? searchParams.get('id') ?? undefined
  const navigate = useNavigate()
  const linkedQuery = useAmplificationPost(workspaceId, postId ?? '')
  const postsQuery = useAmplificationPosts(workspaceId, filter)
  const createMutation = useCreateAmplificationPost(workspaceId)
  const joinMutation = useJoinAmplification(workspaceId)
  const leaveMutation = useLeaveAmplification(workspaceId)

  const posts = postsQuery.data || []

  // The figures describe the whole workspace, whichever tab is selected.
  // On the All tab this is the same query as the list.
  const allQuery = useAmplificationPosts(workspaceId, 'all')
  const allPosts = allQuery.data || []
  const myParticipations = allPosts.filter((p) => p.current_user_participated).length
  const teamEngagement = allPosts.reduce((sum, p) => sum + p.participant_count, 0)
  const unjoined = allPosts.filter((p) => p.participant_count === 0).length

  const handleCreate = (data: CreateAmplificationPostInput) => {
    createMutation.mutate(data, {
      onSuccess: () => {
        setModalOpen(false)
        track('amplification_submitted', { platform: data.platform })
      },
    })
  }

  const handleJoin = (id: string) => {
    joinMutation.mutate(id, { onSuccess: () => track('amplification_joined', { post_id: id }) })
  }

  const handleLeave = (id: string, participantId: string) => {
    leaveMutation.mutate({ postId: id, participantId })
  }

  const rowProps = {
    workspaceId,
    currentUserId: currentUser?.id,
    onJoin: handleJoin,
    onLeave: handleLeave,
    joinLoading: joinMutation.isPending,
    leaveLoading: leaveMutation.isPending,
  }

  return (
    <div className="space-y-8">
      <PageHeader
        title="Amplification"
        description={allQuery.isLoading ? 'Requests to share a teammate\'s post.' : amplificationSentence(allPosts.length, unjoined)}
        className="mb-0"
        action={
          <Button onClick={() => setModalOpen(true)}>
            <PlusIcon className="mr-2 h-4 w-4" aria-hidden />
            Submit post
          </Button>
        }
      />

      <dl className="flex flex-wrap gap-x-10 gap-y-4">
        <Figure label="Total amplifications" value={allPosts.length} />
        <Figure label="My participations" value={myParticipations} />
        <Figure label="Team engagement" value={teamEngagement} />
      </dl>

      {postId && (
        <section aria-labelledby="linked-post">
          <div className="flex items-center justify-between border-b border-border-default pb-2">
            <h2 id="linked-post" className="text-sm font-medium text-text-primary">The request you opened</h2>
            <Button variant="ghost" size="sm" onClick={() => navigate('/amplification', { replace: true })}>
              Close
            </Button>
          </div>
          {linkedQuery.data ? (
            <ul aria-label="The request you opened"><AmplificationRow post={linkedQuery.data} {...rowProps} /></ul>
          ) : linkedQuery.isError ? (
            <p role="alert" className="py-4 text-text-secondary">That request could not be opened. It may have been removed.</p>
          ) : (
            <p className="py-4 text-text-tertiary">Opening the request…</p>
          )}
        </section>
      )}

      <div>
        <Tabs value={filter} onValueChange={(v) => setFilter(v as Filter)}>
          <TabsList className="h-auto w-full justify-start gap-6 rounded-none border-b border-border-subtle bg-transparent p-0">
            {FILTERS.map((f) => (
              <TabsTrigger key={f.value} value={f.value} className={TAB_CLASS}>{f.label}</TabsTrigger>
            ))}
          </TabsList>
        </Tabs>

        {postsQuery.isLoading ? (
          <p className="py-6 text-text-tertiary">Loading requests…</p>
        ) : posts.length === 0 ? (
          <p className="py-6 text-text-secondary">{FILTERS.find((f) => f.value === filter)?.empty}</p>
        ) : (
          <ul aria-label="Amplification requests">
            {posts.map((post) => <AmplificationRow key={post.id} post={post} {...rowProps} />)}
          </ul>
        )}
      </div>

      <SubmitAmplificationModal
        open={modalOpen}
        onOpenChange={setModalOpen}
        onSubmit={handleCreate}
        loading={createMutation.isPending}
        workspaceId={workspaceId}
      />
    </div>
  )
}
