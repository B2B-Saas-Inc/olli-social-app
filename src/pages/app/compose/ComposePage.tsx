import { useState, useCallback, useEffect, useMemo, useRef } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { Sparkles } from 'lucide-react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePostHog } from '@/hooks/usePostHog'
import { usePlanFeatures } from '@/hooks/usePlanFeatures'
import { monthlyAiUsage } from '@/utils/monthlyAiUsage'
import { AIAssistPanel } from '@/components/compose/AIAssistPanel'
import { ArticleGallery } from '@/components/compose/ArticleGallery'
import { CampaignPanel } from '@/components/compose/CampaignPanel'
import { PromptsPanel } from '@/components/compose/PromptsPanel'
import { FreeFormPanel } from '@/components/compose/FreeFormPanel'
import { PostEditor, type DraftStatus, type EditorTab } from '@/components/compose/PostEditor'
import { DraftLinkImage } from '@/components/compose/DraftLinkImage'
import { PublishPanel } from '@/components/compose/PublishPanel'
import { PageHeader } from '@/components/shared/PageHeader'
import { SideColumnLayout, SideColumnToggle } from '@/components/layout/SideColumn'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Progress } from '@/components/ui/progress'
import { Badge } from '@/components/ui/badge'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { assetsApi } from '@/api/assets'
import { draftsApi } from '@/api/drafts'
import { socialAccountsApi } from '@/api/socialAccounts'
import {
  COMPOSER_PLATFORMS, emptyComposer, fileIdsIn, fromDraftFields, hasText, resolvePost,
  setPlatformPosts, splitThread, toDraftFields, type ComposerState,
} from '@/lib/composer'
import { assetMedia, measureMedia } from '@/lib/mediaInfo'
import { displayText, renderMentions } from '@/lib/mentions'
import { useMentionDirectory } from '@/hooks/useMentionDirectory'
import { useShortLinkSettings } from '@/hooks/useShortLinkSettings'
import { apiErrorMessage } from '@/utils/apiError'
import type { RssFeedItem, SocialPlatform } from '@/types'

export default function ComposePage() {
  const { workspace } = useWorkspace()
  const { track } = usePostHog()
  const plan = usePlanFeatures(workspace?.slug ?? '')
  const usage = monthlyAiUsage(plan.workspaceData)

  const [state, setState] = useState<ComposerState>(emptyComposer)
  const [selectedTab, setTab] = useState<EditorTab>('original')
  const [isAIPanelOpen, setIsAIPanelOpen] = useState(false)
  const [activeDraftId, setActiveDraftId] = useState<string | null>(null)
  const [activeCampaignId, setActiveCampaignId] = useState<string | null>(null)
  const [draftStatus, setDraftStatus] = useState<DraftStatus>('unsaved')

  const [searchParams] = useSearchParams()

  const accountsQuery = useQuery({
    queryKey: ['social-accounts', workspace?.id],
    queryFn: () => socialAccountsApi.list(workspace!.id),
    enabled: !!workspace?.id,
  })
  // Only networks with a connection that works get a tab.
  const working = (accountsQuery.data?.accounts ?? []).filter((a) => !a.needs_reconnect)
  const platforms = COMPOSER_PLATFORMS.filter((p) => working.some((a) => a.platform === p))
  const tab: EditorTab = selectedTab === 'advanced' || (selectedTab !== 'original' && platforms.includes(selectedTab)) ? selectedTab : 'original'
  // The text AI tools read and write: the Advanced tab has none of its own.
  const textTab: 'original' | SocialPlatform = tab === 'advanced' ? 'original' : tab
  // What AI tools write for when the original is open.
  const platform: SocialPlatform = textTab === 'original' ? (platforms[0] ?? 'linkedin') : textTab
  // Tags read as names in the original, and as each network shows them in its tab.
  const currentContent = textTab === 'original' ? displayText(state.text) : renderMentions(textTab, resolvePost(state, textTab).posts.join('\n\n'))
  useShortLinkSettings(workspace?.id)
  useMentionDirectory(workspace?.id, [state.text, ...Object.values(state.versions).flatMap((own) => [own?.text ?? '', ...(own?.replies ?? [])])])

  // Load draft from query param (?draft=<id>) when navigating from Drafts page
  const draftParam = searchParams.get('draft')
  useEffect(() => {
    if (!draftParam || !workspace?.id) return
    let stale = false
    const load = async () => {
      const draft = await draftsApi.get(workspace.id, draftParam)
      const files = await Promise.all(fileIdsIn(draft).map(async (id) => {
        try {
          const media = assetMedia(await assetsApi.get(workspace.id, id))
          const measured = media.url && media.type ? await measureMedia(media.url, media.type) : {}
          return [id, { ...media, ...measured }] as const
        } catch (error) {
          // Only a file that is gone is dropped. Any other failure stops the load,
          // so that saving cannot detach a file that is still there.
          if ((error as { response?: { status?: number } }).response?.status === 404) return null
          throw error
        }
      }))
      if (stale) return
      setState(fromDraftFields(draft, new Map(files.filter((file) => file !== null))))
      setTab('original')
      setActiveDraftId(draft.id)
      setDraftStatus('saved')
      setActiveCampaignId(draft.campaign?.id ?? (draft as { campaign_id?: string }).campaign_id ?? null)
    }
    load().catch(() => {
      if (!stale) toast.error('Failed to load draft')
    })
    return () => {
      stale = true
    }
  }, [draftParam, workspace?.id])

  // Start from text another page passed (?text=), such as the Feed's "Write a
  // post": the link and the clipped quote. Never over a draft being loaded.
  const textParam = searchParams.get('text')
  // An open slot from the Calendar's week view: its time and its window's networks.
  const slotAt = searchParams.get('at')
  const slotNetworks = searchParams.get('networks')
  const slot = useMemo(
    () => (slotAt && !Number.isNaN(Date.parse(slotAt)) ? { at: slotAt, networks: (slotNetworks ?? '').split(',').filter(Boolean) } : null),
    [slotAt, slotNetworks],
  )
  useEffect(() => {
    if (!textParam || draftParam) return
    setState((current) => (hasText(current) ? current : { ...emptyComposer(), text: textParam.slice(0, 10_000) }))
  }, [textParam, draftParam])

  // Debounced draft auto-save while a draft is active
  const debounceRef = useRef<ReturnType<typeof setTimeout> | null>(null)
  useEffect(() => {
    if (!activeDraftId || !workspace?.id || !hasText(state)) return
    if (debounceRef.current) clearTimeout(debounceRef.current)
    debounceRef.current = setTimeout(() => {
      setDraftStatus('saving')
      draftsApi.update(workspace.id, activeDraftId, toDraftFields(state))
        .then(() => setDraftStatus('saved'))
        .catch(() => setDraftStatus('failed'))
    }, 800)
    return () => {
      if (debounceRef.current) clearTimeout(debounceRef.current)
    }
  }, [state, activeDraftId, workspace?.id])

  const saveDraft = async () => {
    if (!workspace?.id) return
    setDraftStatus('saving')
    try {
      const fields = toDraftFields(state)
      if (activeDraftId) {
        await draftsApi.update(workspace.id, activeDraftId, fields)
      } else {
        const draft = await draftsApi.create(workspace.id, { ...fields, campaign_id: activeCampaignId ?? undefined })
        setActiveDraftId(draft.id)
      }
      setDraftStatus('saved')
    } catch (error) {
      setDraftStatus('failed')
      toast.error(apiErrorMessage(error, 'The draft was not saved.'))
    }
  }

  // New text lands on whichever tab is open.
  const writeToTab = useCallback(
    (update: (current: string) => string) => {
      setState((current) => {
        if (textTab === 'original') return { ...current, text: update(current.text) }
        const { posts } = resolvePost(current, textTab)
        const text = update(posts.join('\n\n'))
        return setPlatformPosts(current, textTab, textTab === 'twitter' ? splitThread(text) : [text])
      })
    },
    [textTab]
  )

  const handleInsertContent = useCallback(
    (newContent: string, draftId?: string, campaignId?: string) => {
      writeToTab(() => newContent)
      // A draft made for one network's tab is not the one holding the original.
      if (draftId && textTab === 'original') {
        setActiveDraftId(draftId)
        setDraftStatus('saved')
      }
      if (campaignId) setActiveCampaignId(campaignId)
      track('ai_feature_used', { feature: 'generate_post', platform })
    },
    [writeToTab, textTab, track, platform]
  )

  const handleAppendContent = useCallback(
    (appendText: string) => {
      writeToTab((current) => current + appendText)
      track('ai_feature_used', { feature: 'append_content', platform })
    },
    [writeToTab, track, platform]
  )

  const handleCopy = () => {
    navigator.clipboard.writeText(currentContent)
    toast.success('Copied to clipboard')
    track('compose_copied', { platform: textTab, length: currentContent.length })
  }

  const handleClear = () => {
    setState(emptyComposer())
    setTab('original')
    setActiveDraftId(null)
    setActiveCampaignId(null)
    setDraftStatus('unsaved')
  }

  return (
    <div className="space-y-6">
      <PageHeader
        title="Compose"
        description="Create and refine content with AI assistance"
        action={
          <div className="flex items-center gap-2">
            <SideColumnToggle page="compose" />
            <Button
              variant="outline"
              onClick={() => setIsAIPanelOpen(!isAIPanelOpen)}
            >
              <Sparkles className="h-4 w-4 mr-2" />
              {isAIPanelOpen ? 'Hide AI Assist' : 'AI Assist'}
            </Button>
          </div>
        }
      />

      {/* Article gallery -- scrolls horizontally across top */}
      <ArticleGallery
        activeCampaignId={activeCampaignId}
        onArticleSelect={(item: RssFeedItem) => {
          writeToTab((current) => (current ? `${current}\n\n${item.url}` : item.url))
          track('compose_article_selected', { feed_item_id: item.id })
        }}
      />

      {/* Main content area: tabs + editor; AI usage in the side column */}
      <SideColumnLayout page="compose" sideLabel="AI usage" side={
          <Card>
            <CardContent className="space-y-2 p-4">
              <div className="flex items-center justify-between">
                <span className="text-sm font-medium">AI Usage This Month</span>
                {usage?.percent != null && <Badge variant="secondary">{usage.percent}%</Badge>}
              </div>
              {usage ? (
                <>
                  {usage.percent != null && <Progress aria-label="Monthly AI request allowance used" aria-valuenow={usage.percent} value={usage.percent} />}
                  <p className="text-sm">
                    {usage.requests.toLocaleString()} {usage.limit === null ? 'requests · Unlimited plan allowance'
                      : `of ${usage.limit.toLocaleString()} requests used`}
                  </p>
                  <p className="text-xs text-muted-foreground">{usage.tokens.toLocaleString()} tokens used</p>
                </>
              ) : <p className="text-sm text-muted-foreground">{plan.isLoading ? 'Loading usage…' : 'Usage unavailable.'}</p>}
            </CardContent>
          </Card>
      }>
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
          {workspace && (
            <>
              {(!draftParam || activeDraftId === draftParam) && (
                <DraftLinkImage key={workspace.id + (draftParam ?? '')} workspaceId={workspace.id} state={state} onChange={setState} />
              )}
              <PostEditor
                workspaceId={workspace.id}
                state={state}
                onChange={setState}
                platforms={platforms}
                youtubeVisibilities={[...new Set(['private', ...working.filter(a => a.platform === 'youtube').flatMap(a => a.youtube_visibilities ?? [])])]}
                accountsLoaded={accountsQuery.isSuccess}
                tab={tab}
                onTabChange={setTab}
                draftStatus={draftStatus}
                onSaveDraft={saveDraft}
                onCopy={handleCopy}
                onClear={handleClear}
                signoff={plan.workspaceData?.features.remove_olli_signoff === false}
              />
              <PublishPanel key={workspace.id}
                workspaceId={workspace.id}
                state={state}
                accountsQuery={accountsQuery}
                slot={slot}
                preselect={searchParams.get('accounts') === 'company' ? 'company' : null}
                campaignId={activeCampaignId}
                xLocked={plan.workspaceData?.features.x_publishing === false}
                onLinksChange={(links) => setState((current) => ({ ...current, links }))}
                signoff={plan.workspaceData?.features.remove_olli_signoff === false}
                onPublished={(scheduled, published) => {
                  track(scheduled ? 'post_scheduled' : 'post_published', { platforms: published, method: scheduled ? 'schedule' : 'post_now' })
                  handleClear()
                }}
              />
            </>
          )}
        </div>
      </SideColumnLayout>

      {/* AI Assist Panel (slide-out overlay) */}
      {isAIPanelOpen && (
        <AIAssistPanel
          isOpen={isAIPanelOpen}
          onClose={() => setIsAIPanelOpen(false)}
          currentContent={currentContent}
          platform={platform}
          onInsertContent={handleInsertContent}
          onAppendContent={handleAppendContent}
        />
      )}
    </div>
  )
}
