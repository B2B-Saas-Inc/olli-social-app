import { useState, useCallback, useEffect, useRef } from 'react'
import { useSearchParams } from 'react-router-dom'
import {
  Sparkles, Copy, RotateCcw,
} from 'lucide-react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePostHog } from '@/hooks/usePostHog'
import { useAIUsage } from '@/hooks/useAI'
import { AIAssistPanel } from '@/components/compose/AIAssistPanel'
import { ArticleGallery } from '@/components/compose/ArticleGallery'
import { CampaignPanel } from '@/components/compose/CampaignPanel'
import { PromptsPanel } from '@/components/compose/PromptsPanel'
import { FreeFormPanel } from '@/components/compose/FreeFormPanel'
import { PublishPanel } from '@/components/compose/PublishPanel'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { Progress } from '@/components/ui/progress'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { Badge } from '@/components/ui/badge'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { cn } from '@/lib/utils'
import { draftsApi } from '@/api/drafts'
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

  const [content, setContent] = useState('')
  const [platform, setPlatform] = useState('linkedin')
  const [isAIPanelOpen, setIsAIPanelOpen] = useState(false)
  const [activeDraftId, setActiveDraftId] = useState<string | null>(null)
  const [activeCampaignId, setActiveCampaignId] = useState<string | null>(null)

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

            </CardContent>
          </Card>

          {workspace && (
            <PublishPanel
              workspaceId={workspace.id}
              content={content}
              campaignId={activeCampaignId}
              onPublished={(scheduled, platforms) => {
                track(scheduled ? 'post_scheduled' : 'post_published', { platforms, method: scheduled ? 'schedule' : 'post_now' })
                handleClear()
              }}
            />
          )}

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
    </div>
  )
}
