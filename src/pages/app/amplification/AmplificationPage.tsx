import { useState, useEffect, useRef, useCallback } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import {
  Zap, Users, ExternalLink, Plus, Heart, MessageSquare,
  Share2, Check, LogOut, Loader2, AlertCircle, Link, Eye, BadgeCheck,
} from 'lucide-react'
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
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent } from '@/components/ui/card'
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

const METRIC_ICONS = { impressions: Eye, likes: Heart, comments: MessageSquare, shares: Share2 } as const

function StatCard({ title, value, icon: Icon, color }: {
  title: string
  value: number
  icon: React.ElementType
  color: string
}) {
  return (
    <Card>
      <CardContent className="p-5">
        <div className="flex items-center justify-between">
          <div>
            <p className="text-sm text-muted-foreground">{title}</p>
            <p className="text-2xl font-bold mt-1">{formatNumber(value)}</p>
          </div>
          <div className={cn('flex h-10 w-10 items-center justify-center rounded-lg', color)}>
            <Icon className="h-5 w-5" />
          </div>
        </div>
      </CardContent>
    </Card>
  )
}

function ParticipantAvatars({ participants, max = 5 }: {
  participants: AmplificationPost['participants']
  max?: number
}) {
  const visible = participants.slice(0, max)
  const remaining = participants.length - max

  return (
    <div className="flex items-center -space-x-2">
      {visible.map((p) => (
        <Avatar
          key={p.id}
          title={`${p.display_name || 'Member'}: ${verificationLabel(p.verification)}`}
          className={cn(
            'h-7 w-7 border-2 border-background',
            p.verification === 'verified' && 'border-status-positive-border',
          )}
        >
          <AvatarImage src={p.photo_url || undefined} />
          <AvatarFallback className="text-[10px]">
            {getInitials(p.display_name || '?')}
          </AvatarFallback>
        </Avatar>
      ))}
      {remaining > 0 && (
        <div className="flex h-7 w-7 items-center justify-center rounded-full border-2 border-background bg-muted text-[10px] font-medium text-muted-foreground">
          +{remaining}
        </div>
      )}
    </div>
  )
}

function MetricChip({ icon: Icon, label, value }: {
  icon: React.ElementType
  label: string
  value: number | undefined
}) {
  if (value === undefined || value === null) return null
  return (
    <div className="flex items-center gap-1 text-sm text-muted-foreground">
      <Icon className="h-3.5 w-3.5" />
      <span>{formatNumber(value)}</span>
      <span className="sr-only">{label}</span>
    </div>
  )
}

function AmplificationCard({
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

  return (
    <Card className="flex flex-col">
      <CardContent className="flex flex-1 flex-col p-5">
        <div className="flex items-center justify-between mb-3">
          <Badge variant="secondary" className={platformColor(post.platform)}>
            {post.platform}
          </Badge>
          {!post.live_links?.length && post.post_url && (
            <a
              href={post.post_url}
              target="_blank"
              rel="noopener noreferrer"
              className="text-muted-foreground hover:text-foreground transition-colors"
            >
              <ExternalLink className="h-4 w-4" />
            </a>
          )}
        </div>

        {post.content_preview && (
          <p className="text-sm text-foreground line-clamp-3 mb-3">
            {post.content_preview}
          </p>
        )}

        {!hasOptions && !!post.live_links?.length && (
          <ul className="mb-3 space-y-1">
            {post.live_links.map(link => <li key={link.url}>
              <a href={link.url} target="_blank" rel="noopener noreferrer" className="text-sm text-primary underline">
                {networkName(link.platform)}{link.name && ` · ${link.name}`}
              </a>
            </li>)}
          </ul>
        )}

        {post.target_audience && (
          <div className="mb-3">
            <Badge variant="outline" className="text-xs font-normal">
              {post.target_audience}
            </Badge>
          </div>
        )}

        {post.submitted_by && (
          <div className="flex items-center gap-2 mb-3">
            <Avatar className="h-6 w-6">
              <AvatarImage src={post.submitted_by.photo_url || undefined} />
              <AvatarFallback className="text-[10px]">
                {getInitials(post.submitted_by.display_name || '?')}
              </AvatarFallback>
            </Avatar>
            <span className="text-xs text-muted-foreground">
              {post.submitted_by.display_name || 'Unknown'}
            </span>
            <span className="text-xs text-muted-foreground">
              {formatRelative(post.created_at)}
            </span>
          </div>
        )}

        <div className="flex items-center gap-3 mb-3">
          <Users className="h-4 w-4 text-muted-foreground shrink-0" />
          {participants.length > 0 ? (
            <ParticipantAvatars participants={participants} />
          ) : (
            <span className="text-xs text-muted-foreground">No participants yet</span>
          )}
          <span className="text-xs text-muted-foreground ml-auto">
            {post.participant_count} joined
            {!!post.verified_action_count && ` · ${post.verified_action_count} verified`}
          </span>
        </div>

        {metrics.length > 0 && (
          <div className="flex items-center gap-4 mb-4">
            {metrics.map(({ key, value }) => (
              <MetricChip key={key} icon={METRIC_ICONS[key]} label={key === 'impressions' ? 'reach' : key} value={value} />
            ))}
          </div>
        )}

        {hasOptions && (
          <div className="mb-4">
            <OneClickActions
              postId={post.id}
              workspaceId={workspaceId}
              options={post.my_options}
              actions={post.my_actions}
            />
          </div>
        )}

        <div className="mt-auto">
          {participated ? (
            <div className="flex items-center gap-2">
              <Badge variant="secondary" className="bg-status-positive-subtle text-status-positive-text border-status-positive-border">
                {currentParticipant?.verification === 'verified'
                  ? <BadgeCheck className="h-3 w-3 mr-1" />
                  : <Check className="h-3 w-3 mr-1" />}
                {verificationLabel(currentParticipant?.verification)}
              </Badge>
              <Button
                variant="ghost"
                size="sm"
                className="text-muted-foreground"
                disabled={leaveLoading}
                onClick={() => {
                  if (currentParticipant) {
                    onLeave(post.id, currentParticipant.id)
                  }
                }}
              >
                <LogOut className="h-3.5 w-3.5 mr-1" />
                Leave
              </Button>
            </div>
          ) : (
            <Button
              size="sm"
              disabled={joinLoading}
              onClick={() => onJoin(post.id)}
            >
              <Zap className="h-3.5 w-3.5 mr-1" />
              Join Amplification
            </Button>
          )}
        </div>
      </CardContent>
    </Card>
  )
}

function OgPreviewCard({ preview }: { preview: OgPreview }) {
  return (
    <div className="rounded-lg border bg-muted/40 overflow-hidden">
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
      setUrlError('Unsupported URL. Paste a LinkedIn, X, Threads, Bluesky, Facebook or Instagram post link.')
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
          <DialogTitle>Submit Post for Amplification</DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="flex flex-col gap-4 overflow-y-auto min-h-0 -mx-6 px-6">
          <div className="space-y-2">
            <Label htmlFor="amp-url">Post URL</Label>
            <div className="relative">
              <Link className="absolute left-3 top-1/2 -translate-y-1/2 h-4 w-4 text-muted-foreground" />
              <Input
                id="amp-url"
                placeholder="Paste a social media post link..."
                value={postUrl}
                onChange={(e) => handleUrlChange(e.target.value)}
                className="pl-9"
                autoFocus
              />
            </div>
            {urlError && (
              <div className="flex items-center gap-1.5 text-sm text-destructive">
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
              Fetching preview...
            </div>
          )}

          {ogPreview && !previewLoading && <OgPreviewCard preview={ogPreview} />}

          <div className="space-y-2">
            <Label htmlFor="amp-preview">
              Suggested Amplification Message
              <span className="ml-1 text-xs text-muted-foreground">(optional)</span>
            </Label>
            <Textarea
              id="amp-preview"
              placeholder="Suggest what teammates should say when amplifying..."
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
              {loading ? 'Submitting...' : 'Submit for Amplification'}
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
  const [filter, setFilter] = useState<'all' | 'mine' | 'joined'>('all')
  const [modalOpen, setModalOpen] = useState(false)

  const { postId } = useParams()
  const navigate = useNavigate()
  const linkedQuery = useAmplificationPost(workspaceId, postId ?? '')
  const postsQuery = useAmplificationPosts(workspaceId, filter)
  const createMutation = useCreateAmplificationPost(workspaceId)
  const joinMutation = useJoinAmplification(workspaceId)
  const leaveMutation = useLeaveAmplification(workspaceId)

  const posts = postsQuery.data || []

  // The stat cards describe the whole workspace, whichever tab is selected.
  // On the All tab this is the same query as the list.
  const allPosts = useAmplificationPosts(workspaceId, 'all').data || []

  const totalAmplifications = allPosts.length
  const myParticipations = allPosts.filter((p) => p.current_user_participated).length
  const teamEngagement = allPosts.reduce((sum, p) => sum + p.participant_count, 0)

  const handleCreate = (data: CreateAmplificationPostInput) => {
    createMutation.mutate(data, {
      onSuccess: () => {
        setModalOpen(false)
        track('amplification_submitted', { platform: data.platform })
      },
    })
  }

  const handleJoin = (postId: string) => {
    joinMutation.mutate(postId, {
      onSuccess: () => {
        track('amplification_joined', { post_id: postId })
      },
    })
  }

  const handleLeave = (postId: string, participantId: string) => {
    leaveMutation.mutate({ postId, participantId })
  }

  return (
    <div className="space-y-6">
      <PageHeader
        title="Amplification"
        description="Boost your content reach through team amplification"
        action={
          <Button onClick={() => setModalOpen(true)}>
            <Plus className="h-4 w-4 mr-2" />
            Submit Post
          </Button>
        }
      />

      {postId && (
        <section aria-labelledby="linked-post" className="space-y-3">
          <div className="flex items-center justify-between">
            <h2 id="linked-post" className="text-sm font-medium">Linked post</h2>
            <Button variant="ghost" size="sm" onClick={() => navigate('/amplification', { replace: true })}>
              Close
            </Button>
          </div>
          {linkedQuery.data ? (
            <div className="grid gap-4 md:grid-cols-2">
              <AmplificationCard
                post={linkedQuery.data}
                workspaceId={workspaceId}
                currentUserId={currentUser?.id}
                onJoin={handleJoin}
                onLeave={handleLeave}
                joinLoading={joinMutation.isPending}
                leaveLoading={leaveMutation.isPending}
              />
            </div>
          ) : linkedQuery.isError ? (
            <p role="alert" className="text-sm text-muted-foreground">
              That amplification post couldn&apos;t be opened. It may have been removed.
            </p>
          ) : (
            <LoadingSpinner />
          )}
        </section>
      )}

      <div className="grid gap-4 sm:grid-cols-3">
        <StatCard
          title="Total Amplifications"
          value={totalAmplifications}
          icon={Zap}
          color="bg-status-warning-subtle text-status-warning-text"
        />
        <StatCard
          title="My Participations"
          value={myParticipations}
          icon={Check}
          color="bg-status-positive-subtle text-status-positive-text"
        />
        <StatCard
          title="Team Engagement"
          value={teamEngagement}
          icon={Users}
          color="bg-status-info-subtle text-status-info-text"
        />
      </div>

      <Tabs value={filter} onValueChange={(v) => setFilter(v as typeof filter)}>
        <TabsList>
          <TabsTrigger value="all">All</TabsTrigger>
          <TabsTrigger value="mine">My Submissions</TabsTrigger>
          <TabsTrigger value="joined">Joined</TabsTrigger>
        </TabsList>
      </Tabs>

      {postsQuery.isLoading ? (
        <LoadingSpinner />
      ) : posts.length === 0 ? (
        <EmptyState
          icon={Zap}
          title="No amplification posts yet"
          description={
            filter === 'all'
              ? 'Submit a post to get your team amplifying your content.'
              : filter === 'mine'
              ? 'You have not submitted any posts for amplification yet.'
              : 'You have not joined any amplification posts yet.'
          }
          actionLabel="Submit Post"
          onAction={() => setModalOpen(true)}
        />
      ) : (
        <div className="grid gap-4 md:grid-cols-2">
          {posts.map((post) => (
            <AmplificationCard
              key={post.id}
              post={post}
              workspaceId={workspaceId}
              currentUserId={currentUser?.id}
              onJoin={handleJoin}
              onLeave={handleLeave}
              joinLoading={joinMutation.isPending}
              leaveLoading={leaveMutation.isPending}
            />
          ))}
        </div>
      )}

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
