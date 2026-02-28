import { useState } from 'react'
import {
  Zap, Users, TrendingUp, ExternalLink, Plus, Heart, MessageSquare,
  Share2, Check, LogOut, Linkedin, Twitter, Facebook, Instagram,
} from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { usePostHog } from '@/hooks/usePostHog'
import {
  useAmplificationPosts,
  useCreateAmplificationPost,
  useJoinAmplification,
  useLeaveAmplification,
} from '@/hooks/useAmplification'
import type { AmplificationPost, CreateAmplificationPostInput } from '@/api/amplification'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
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
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { cn, formatRelative, formatNumber, getInitials, platformColor } from '@/lib/utils'

const PLATFORM_OPTIONS = [
  { value: 'linkedin', label: 'LinkedIn', icon: Linkedin },
  { value: 'twitter', label: 'Twitter / X', icon: Twitter },
  { value: 'facebook', label: 'Facebook', icon: Facebook },
  { value: 'instagram', label: 'Instagram', icon: Instagram },
]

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
        <Avatar key={p.id} className="h-7 w-7 border-2 border-background">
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
  currentUserId,
  onJoin,
  onLeave,
  joinLoading,
  leaveLoading,
}: {
  post: AmplificationPost
  currentUserId: string | undefined
  onJoin: (postId: string) => void
  onLeave: (postId: string, participantId: string) => void
  joinLoading: boolean
  leaveLoading: boolean
}) {
  const participated = post.current_user_participated
  const currentParticipant = post.participants.find((p) => p.id === currentUserId)

  return (
    <Card className="flex flex-col">
      <CardContent className="flex flex-1 flex-col p-5">
        <div className="flex items-center justify-between mb-3">
          <Badge variant="secondary" className={platformColor(post.platform)}>
            {post.platform}
          </Badge>
          {post.post_url && (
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
          {post.participants.length > 0 ? (
            <ParticipantAvatars participants={post.participants} />
          ) : (
            <span className="text-xs text-muted-foreground">No participants yet</span>
          )}
          <span className="text-xs text-muted-foreground ml-auto">
            {post.participant_count} joined
          </span>
        </div>

        <div className="flex items-center gap-4 mb-4">
          <MetricChip icon={Heart} label="likes" value={post.metrics?.likes} />
          <MetricChip icon={MessageSquare} label="comments" value={post.metrics?.comments} />
          <MetricChip icon={Share2} label="shares" value={post.metrics?.shares} />
        </div>

        <div className="mt-auto">
          {participated ? (
            <div className="flex items-center gap-2">
              <Badge variant="secondary" className="bg-green-50 text-green-700 border-green-200">
                <Check className="h-3 w-3 mr-1" />
                Joined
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

function SubmitAmplificationModal({
  open,
  onOpenChange,
  onSubmit,
  loading,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  onSubmit: (data: CreateAmplificationPostInput) => void
  loading: boolean
}) {
  const [platform, setPlatform] = useState('')
  const [postUrl, setPostUrl] = useState('')
  const [originalPostId, setOriginalPostId] = useState('')
  const [contentPreview, setContentPreview] = useState('')
  const [targetAudience, setTargetAudience] = useState('')

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    if (!platform || !originalPostId) return
    onSubmit({
      original_post_id: originalPostId,
      platform,
      post_url: postUrl || undefined,
      content_preview: contentPreview || undefined,
      target_audience: targetAudience || undefined,
    })
    setPlatform('')
    setPostUrl('')
    setOriginalPostId('')
    setContentPreview('')
    setTargetAudience('')
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="sm:max-w-[500px]">
        <DialogHeader>
          <DialogTitle>Submit Post for Amplification</DialogTitle>
        </DialogHeader>
        <form onSubmit={handleSubmit} className="space-y-4">
          <div className="space-y-2">
            <Label htmlFor="amp-platform">Platform</Label>
            <Select value={platform} onValueChange={setPlatform}>
              <SelectTrigger id="amp-platform">
                <SelectValue placeholder="Select platform" />
              </SelectTrigger>
              <SelectContent>
                {PLATFORM_OPTIONS.map((opt) => (
                  <SelectItem key={opt.value} value={opt.value}>
                    {opt.label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>

          <div className="space-y-2">
            <Label htmlFor="amp-post-id">Post ID</Label>
            <Input
              id="amp-post-id"
              placeholder="Original post identifier"
              value={originalPostId}
              onChange={(e) => setOriginalPostId(e.target.value)}
              required
            />
          </div>

          <div className="space-y-2">
            <Label htmlFor="amp-url">Post URL</Label>
            <Input
              id="amp-url"
              type="url"
              placeholder="https://linkedin.com/posts/..."
              value={postUrl}
              onChange={(e) => setPostUrl(e.target.value)}
            />
          </div>

          <div className="space-y-2">
            <Label htmlFor="amp-preview">
              Content Preview
              <span className="ml-1 text-xs text-muted-foreground">
                ({contentPreview.length}/280)
              </span>
            </Label>
            <Textarea
              id="amp-preview"
              placeholder="Brief preview of the post content..."
              value={contentPreview}
              onChange={(e) => {
                if (e.target.value.length <= 280) {
                  setContentPreview(e.target.value)
                }
              }}
              rows={3}
              maxLength={280}
            />
          </div>

          <div className="space-y-2">
            <Label htmlFor="amp-audience">Target Audience</Label>
            <Input
              id="amp-audience"
              placeholder="e.g. CTOs at Series B startups"
              value={targetAudience}
              onChange={(e) => setTargetAudience(e.target.value)}
            />
          </div>

          <DialogFooter>
            <Button type="button" variant="outline" onClick={() => onOpenChange(false)}>
              Cancel
            </Button>
            <Button type="submit" disabled={!platform || !originalPostId || loading}>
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

  const postsQuery = useAmplificationPosts(workspaceId, filter)
  const createMutation = useCreateAmplificationPost(workspaceId)
  const joinMutation = useJoinAmplification(workspaceId)
  const leaveMutation = useLeaveAmplification(workspaceId)

  const posts = postsQuery.data || []

  const totalAmplifications = posts.length
  const myParticipations = posts.filter((p) => p.current_user_participated).length
  const teamEngagement = posts.reduce((sum, p) => sum + p.participant_count, 0)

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

      <div className="grid gap-4 sm:grid-cols-3">
        <StatCard
          title="Total Amplifications"
          value={totalAmplifications}
          icon={Zap}
          color="bg-yellow-100 text-yellow-600"
        />
        <StatCard
          title="My Participations"
          value={myParticipations}
          icon={Check}
          color="bg-green-100 text-green-600"
        />
        <StatCard
          title="Team Engagement"
          value={teamEngagement}
          icon={Users}
          color="bg-blue-100 text-blue-600"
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
      />
    </div>
  )
}
