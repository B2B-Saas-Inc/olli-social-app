import { useState, useCallback, useEffect, useRef } from 'react'
import { useSearchParams } from 'react-router-dom'
import {
  Sparkles, Copy, RotateCcw, Send, Calendar,
} from 'lucide-react'
import toast from 'react-hot-toast'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePostHog } from '@/hooks/usePostHog'
import { useAIUsage } from '@/hooks/useAI'
import { AIAssistPanel } from '@/components/compose/AIAssistPanel'
import { ArticleGallery } from '@/components/compose/ArticleGallery'
import { CampaignPanel } from '@/components/compose/CampaignPanel'
import { PromptsPanel } from '@/components/compose/PromptsPanel'
import { FreeFormPanel } from '@/components/compose/FreeFormPanel'
import { LinkedInAccountPicker, buildLinkedInAccounts } from '@/components/compose/LinkedInAccountPicker'
import type { LinkedInAccount } from '@/components/compose/LinkedInAccountPicker'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { Input } from '@/components/ui/input'
import { Progress } from '@/components/ui/progress'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { Badge } from '@/components/ui/badge'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter,
} from '@/components/ui/dialog'
import { cn } from '@/lib/utils'
import { draftsApi } from '@/api/drafts'
import { apiErrorMessage } from '@/utils/apiError'
import { workspacesApi } from '@/api/workspaces'
import type { RssFeedItem } from '@/types'

const PLATFORMS = [
  { value: 'linkedin', label: 'LinkedIn' },
  { value: 'twitter', label: 'Twitter/X' },
  { value: 'facebook', label: 'Facebook' },
  { value: 'instagram', label: 'Instagram' },
  { value: 'slack', label: 'Slack' },
]

const PLATFORM_LIMITS: Record<string, number> = {
  linkedin: 3000,
  twitter: 280,
  facebook: 5000,
  instagram: 2200,
  slack: 4000,
}

export default function ComposePage() {
  const { workspace } = useWorkspace()
  const { track } = usePostHog()
  const { data: aiUsage } = useAIUsage()
  const queryClient = useQueryClient()

  const [content, setContent] = useState('')
  const [platform, setPlatform] = useState('linkedin')
  const [isAIPanelOpen, setIsAIPanelOpen] = useState(false)
  const [activeDraftId, setActiveDraftId] = useState<string | null>(null)
  const [activeCampaignId, setActiveCampaignId] = useState<string | null>(null)

  const [postNowOpen, setPostNowOpen] = useState(false)
  const [scheduleOpen, setScheduleOpen] = useState(false)
  const [selectedAccount, setSelectedAccount] = useState<LinkedInAccount | null>(null)
  const [scheduledAt, setScheduledAt] = useState('')
  const [searchParams] = useSearchParams()

  // Load draft from query param (?draft=<id>) when navigating from Drafts page
  const draftParam = searchParams.get('draft')
  useEffect(() => {
    if (!draftParam || !workspace?.id) return
    draftsApi.get(workspace.id, draftParam).then((draft) => {
      setContent(draft.content || '')
      if (draft.platform) setPlatform(draft.platform)
      setActiveDraftId(draft.id)
      if ((draft as any).campaign_id) setActiveCampaignId((draft as any).campaign_id)
    }).catch(() => {
      toast.error('Failed to load draft')
    })
  }, [draftParam, workspace?.id])

  // Debounced draft auto-save when content changes and a draft is active
  const debounceRef = useRef<ReturnType<typeof setTimeout> | null>(null)
  useEffect(() => {
    if (!activeDraftId || !workspace?.id || !content.trim()) return
    if (debounceRef.current) clearTimeout(debounceRef.current)
    debounceRef.current = setTimeout(() => {
      draftsApi.update(workspace.id, activeDraftId, { content }).catch(() => {
        // Silent fail -- draft update is best-effort
      })
    }, 800)
    return () => {
      if (debounceRef.current) clearTimeout(debounceRef.current)
    }
  }, [content, activeDraftId, workspace?.id])

  const { data: integrations = [] } = useQuery({
    queryKey: ['integrations', workspace?.id],
    queryFn: () => workspacesApi.listIntegrations(workspace!.id),
    enabled: !!workspace?.id,
  })

  const linkedinIntegration = integrations.find(
    (i) => i.platform === 'linkedin' && i.status === 'active'
  ) ?? null

  useEffect(() => {
    if (linkedinIntegration && !selectedAccount) {
      const accounts = buildLinkedInAccounts(linkedinIntegration)
      if (accounts.length > 0) setSelectedAccount(accounts[0])
    }
  }, [linkedinIntegration, selectedAccount])

  const postNowMutation = useMutation({
    mutationFn: async (account: LinkedInAccount) => {
      let draftId = activeDraftId
      if (draftId) {
        await draftsApi.update(workspace!.id, draftId, { content })
      } else {
        const draft = await draftsApi.create(workspace!.id, { content, platform })
        draftId = draft.id
      }
      return draftsApi.publishNow(workspace!.id, draftId, {
        integration_id: account.integrationId,
        author_type: account.authorType,
      })
    },
    onSuccess: () => {
      toast.success('Post sent to LinkedIn!')
      setPostNowOpen(false)
      setContent('')
      setActiveDraftId(null)
      setActiveCampaignId(null)
      queryClient.invalidateQueries({ queryKey: ['drafts'] })
      track('post_published', { platform, method: 'post_now' })
    },
    onError: (error) => {
      toast.error(apiErrorMessage(error, 'Failed to publish post. Please try again.'))
    },
  })

  const scheduleMutation = useMutation({
    mutationFn: async (account: LinkedInAccount) => {
      let draftId = activeDraftId
      if (draftId) {
        await draftsApi.update(workspace!.id, draftId, { content })
      } else {
        const draft = await draftsApi.create(workspace!.id, { content, platform })
        draftId = draft.id
      }
      return draftsApi.schedulePublish(workspace!.id, draftId, {
        integration_id: account.integrationId,
        author_type: account.authorType,
        scheduled_for: new Date(scheduledAt).toISOString(),
      })
    },
    onSuccess: () => {
      toast.success('Post scheduled!')
      setScheduleOpen(false)
      setContent('')
      setScheduledAt('')
      setActiveDraftId(null)
      setActiveCampaignId(null)
      queryClient.invalidateQueries({ queryKey: ['drafts'] })
      track('post_scheduled', { platform })
    },
    onError: (error) => {
      toast.error(apiErrorMessage(error, 'Failed to schedule post. Please try again.'))
    },
  })

  const handleInsertContent = useCallback(
    (newContent: string, draftId?: string, campaignId?: string) => {
      setContent(newContent)
      if (draftId) setActiveDraftId(draftId)
      if (campaignId) setActiveCampaignId(campaignId)
      track('ai_feature_used', { feature: 'generate_post', platform })
    },
    [track, platform]
  )

  const handleAppendContent = useCallback(
    (appendText: string) => {
      setContent((prev) => prev + appendText)
      track('ai_feature_used', { feature: 'append_content', platform })
    },
    [track, platform]
  )

  const usagePercent = aiUsage
    ? Math.min(
        100,
        Math.round(
          ((aiUsage.current_month_tokens ?? 0) / (aiUsage.monthly_token_limit || 1)) * 100
        )
      )
    : 0

  const characterCount = content.length
  const charLimit = PLATFORM_LIMITS[platform] || 3000
  const isOverLimit = characterCount > charLimit

  const handleCopy = () => {
    navigator.clipboard.writeText(content)
    toast.success('Copied to clipboard')
    track('compose_copied', { platform, length: content.length })
  }

  const handleClear = () => {
    setContent('')
    setActiveDraftId(null)
    setActiveCampaignId(null)
  }

  const openPostNow = () => {
    if (!content.trim()) { toast.error('Please write some content first.'); return }
    setSelectedAccount(buildLinkedInAccounts(linkedinIntegration)[0] ?? null)
    setPostNowOpen(true)
  }

  const openSchedule = () => {
    if (!content.trim()) { toast.error('Please write some content first.'); return }
    setSelectedAccount(buildLinkedInAccounts(linkedinIntegration)[0] ?? null)
    setScheduleOpen(true)
  }

  return (
    <div className="space-y-6">
      <PageHeader
        title="Compose"
        description="Create and refine content with AI assistance"
        action={
          <Button
            variant="outline"
            onClick={() => setIsAIPanelOpen(!isAIPanelOpen)}
          >
            <Sparkles className="h-4 w-4 mr-2" />
            {isAIPanelOpen ? 'Hide AI Assist' : 'AI Assist'}
          </Button>
        }
      />

      {/* Article gallery -- scrolls horizontally across top */}
      <ArticleGallery
        activeCampaignId={activeCampaignId}
        onArticleSelect={(item: RssFeedItem) => {
          setContent((prev) => prev ? `${prev}\n\n${item.url}` : item.url)
          track('compose_article_selected', { feed_item_id: item.id })
        }}
      />

      {/* Main content area: tabs + editor */}
      <div className={cn('grid gap-6', isAIPanelOpen ? 'lg:grid-cols-1' : 'grid-cols-1')}>
        {/* Tabbed panels */}
        <Tabs defaultValue="campaigns" className="w-full">
          <TabsList>
            <TabsTrigger value="campaigns">Campaigns</TabsTrigger>
            <TabsTrigger value="prompts">Prompts</TabsTrigger>
            <TabsTrigger value="freeform">Free Form</TabsTrigger>
          </TabsList>

          <TabsContent value="campaigns" className="mt-4">
            <CampaignPanel platform={platform} onInsert={handleInsertContent} />
          </TabsContent>

          <TabsContent value="prompts" className="mt-4">
            <PromptsPanel
              platform={platform}
              onInsert={(content, draftId) => handleInsertContent(content, draftId)}
            />
          </TabsContent>

          <TabsContent value="freeform" className="mt-4">
            <FreeFormPanel />
          </TabsContent>
        </Tabs>

        {/* Shared Editor */}
        <div className="space-y-4">
          <Card>
            <CardHeader className="pb-3">
              <div className="flex items-center justify-between">
                <CardTitle className="text-base">Content Editor</CardTitle>
                <Select value={platform} onValueChange={setPlatform}>
                  <SelectTrigger className="w-36">
                    <SelectValue />
                  </SelectTrigger>
                  <SelectContent>
                    {PLATFORMS.map((p) => (
                      <SelectItem key={p.value} value={p.value}>
                        {p.label}
                      </SelectItem>
                    ))}
                  </SelectContent>
                </Select>
              </div>
            </CardHeader>
            {platform === 'linkedin' && linkedinIntegration && (
              <div className="px-6 pb-2">
                <LinkedInAccountPicker
                  integration={linkedinIntegration}
                  value={selectedAccount}
                  onChange={setSelectedAccount}
                />
              </div>
            )}
            <CardContent className="space-y-3">
              <Textarea
                value={content}
                onChange={(e) => setContent(e.target.value)}
                placeholder={`Write your ${platform} post here...`}
                className="min-h-[250px] resize-none"
              />
              <div className="flex items-center justify-between text-xs">
                <span className={cn(isOverLimit ? 'text-destructive font-medium' : 'text-muted-foreground')}>
                  {characterCount} / {charLimit} characters
                </span>
                <div className="flex items-center gap-2">
                  <Button
                    variant="ghost"
                    size="sm"
                    onClick={handleClear}
                    disabled={!content}
                  >
                    <RotateCcw className="h-3.5 w-3.5 mr-1" />
                    Clear
                  </Button>
                  <Button
                    variant="ghost"
                    size="sm"
                    onClick={handleCopy}
                    disabled={!content}
                  >
                    <Copy className="h-3.5 w-3.5 mr-1" />
                    Copy
                  </Button>
                </div>
              </div>

              {/* Publish actions */}
              {platform === 'linkedin' && (
                <div className="flex gap-2 pt-1 border-t">
                  <Button
                    size="sm"
                    onClick={openPostNow}
                    disabled={!content.trim() || isOverLimit}
                  >
                    <Send className="h-3.5 w-3.5 mr-1" />
                    Post Now
                  </Button>
                  <Button
                    size="sm"
                    variant="outline"
                    onClick={openSchedule}
                    disabled={!content.trim() || isOverLimit}
                  >
                    <Calendar className="h-3.5 w-3.5 mr-1" />
                    Schedule
                  </Button>
                </div>
              )}
            </CardContent>
          </Card>

          {/* AI Usage */}
          {aiUsage && (
            <Card>
              <CardContent className="p-4">
                <div className="flex items-center justify-between mb-2">
                  <span className="text-sm font-medium">AI Usage This Month</span>
                  <Badge variant="secondary" className="text-xs">
                    {usagePercent}%
                  </Badge>
                </div>
                <Progress value={usagePercent} className="h-2" />
                <p className="text-xs text-muted-foreground mt-1">
                  {(aiUsage.current_month_tokens ?? 0).toLocaleString()} /{' '}
                  {(aiUsage.monthly_token_limit ?? 0).toLocaleString()} tokens
                </p>
              </CardContent>
            </Card>
          )}
        </div>
      </div>

      {/* AI Assist Panel (slide-out overlay) */}
      {isAIPanelOpen && (
        <AIAssistPanel
          isOpen={isAIPanelOpen}
          onClose={() => setIsAIPanelOpen(false)}
          currentContent={content}
          platform={platform}
          onInsertContent={handleInsertContent}
          onAppendContent={handleAppendContent}
        />
      )}

      {/* Post Now Dialog */}
      <Dialog open={postNowOpen} onOpenChange={setPostNowOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Post to LinkedIn Now</DialogTitle>
          </DialogHeader>
          <div className="space-y-4 py-2">
            <LinkedInAccountPicker
              integration={linkedinIntegration}
              value={selectedAccount}
              onChange={setSelectedAccount}
            />
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setPostNowOpen(false)}>
              Cancel
            </Button>
            <Button
              onClick={() => selectedAccount && postNowMutation.mutate(selectedAccount)}
              disabled={!selectedAccount || postNowMutation.isPending}
            >
              <Send className="h-4 w-4 mr-2" />
              {postNowMutation.isPending ? 'Publishing...' : 'Publish'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>

      {/* Schedule Dialog */}
      <Dialog open={scheduleOpen} onOpenChange={setScheduleOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Schedule LinkedIn Post</DialogTitle>
          </DialogHeader>
          <div className="space-y-4 py-2">
            <LinkedInAccountPicker
              integration={linkedinIntegration}
              value={selectedAccount}
              onChange={setSelectedAccount}
            />
            <div className="space-y-1.5">
              <label className="text-sm font-medium">Schedule for</label>
              <Input
                type="datetime-local"
                value={scheduledAt}
                onChange={(e) => setScheduledAt(e.target.value)}
                min={new Date(Date.now() + 60_000).toISOString().slice(0, 16)}
              />
            </div>
          </div>
          <DialogFooter>
            <Button variant="outline" onClick={() => setScheduleOpen(false)}>
              Cancel
            </Button>
            <Button
              onClick={() => selectedAccount && scheduleMutation.mutate(selectedAccount)}
              disabled={!selectedAccount || !scheduledAt || scheduleMutation.isPending}
            >
              <Calendar className="h-4 w-4 mr-2" />
              {scheduleMutation.isPending ? 'Scheduling...' : 'Schedule'}
            </Button>
          </DialogFooter>
        </DialogContent>
      </Dialog>
    </div>
  )
}
