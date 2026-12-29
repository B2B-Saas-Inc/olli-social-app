import { useState, useCallback, useEffect, useMemo, useRef } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { SparklesIcon } from '@olli-social/icons/react'
import { PanelRightOpen } from 'lucide-react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePostHog } from '@/hooks/usePostHog'
import { useModuleFlag, usePlanFeatures } from '@/hooks/usePlanFeatures'
import { monthlyAiUsage } from '@/utils/monthlyAiUsage'
import { AIAssistPanel } from '@/components/compose/AIAssistPanel'
import { ArticleGallery } from '@/components/compose/ArticleGallery'
import { CampaignPanel } from '@/components/compose/CampaignPanel'
import { PromptsPanel } from '@/components/compose/PromptsPanel'
import { AgentsPanel } from '@/components/compose/AgentsPanel'
import { PostEditor, SaveDraftButton, type DraftStatus, type EditorTab } from '@/components/compose/PostEditor'
import { DraftLinkImage } from '@/components/compose/DraftLinkImage'
import { PublishPanel } from '@/components/compose/PublishPanel'
import { AccountPicker, unusableAccount } from '@/components/compose/AccountPicker'
import { companyAccounts, stageDrafts, stagedItems, type StagedDraft } from '@/lib/stageDrafts'
import { PLATFORM_NAMES } from '@/lib/social'
import { PageHeader } from '@/components/shared/PageHeader'
import { ComposePreview } from '@/components/compose/ComposePreview'
import { Button } from '@/components/ui/button'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { aiUsageLine, composeSentence } from '@/utils/tabSentences'
import { assetsApi } from '@/api/assets'
import { draftsApi } from '@/api/drafts'
import { liveSuggestion, type ScheduleSuggestion } from '@/utils/scheduleSuggestion'
import { campaignsApi } from '@/api/campaigns'
import { useAuthStore } from '@/stores/authStore'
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

type Source = 'write' | 'campaigns' | 'prompts' | 'articles' | 'agents'

const PREVIEW_KEY = 'olli.compose.preview'

export default function ComposePage() {
  const { workspace } = useWorkspace()
  const { track } = usePostHog()
  const plan = usePlanFeatures(workspace?.slug ?? '')
  const agentsOn = useModuleFlag('ai-agents')
  const usage = monthlyAiUsage(plan.workspaceData)

  const [state, setState] = useState<ComposerState>(emptyComposer)
  const [selectedTab, setTab] = useState<EditorTab>('original')
  const [isAIPanelOpen, setIsAIPanelOpen] = useState(false)
  const [activeDraftId, setActiveDraftId] = useState<string | null>(null)
  // Every draft staged into the editor together (agent drafts, one per network).
  const [stagedDraftIds, setStagedDraftIds] = useState<string[]>([])
  const [activeCampaignId, setActiveCampaignId] = useState<string | null>(null)
  // The scheduling agent's time for the draft opened from Drafts.
  const [suggestion, setSuggestion] = useState<ScheduleSuggestion | null>(null)
  const [reviewId, setReviewId] = useState<string | null>(null)
  const [draftStatus, setDraftStatus] = useState<DraftStatus>('unsaved')
  // Write first, then the places to start from (owner feedback, 2026-12-17).
  const [selectedSource, setSource] = useState<Source>('write')
  const [previewOpen, setPreviewOpen] = useState(() => localStorage.getItem(PREVIEW_KEY) !== 'closed')
  const togglePreview = (open: boolean) => {
    setPreviewOpen(open)
    localStorage.setItem(PREVIEW_KEY, open ? 'open' : 'closed')
  }
  // The accounts chosen in Publish to; their networks get the editor's tabs.
  const [selectedAccounts, setSelectedAccounts] = useState<string[]>([])

  const [searchParams] = useSearchParams()

  const accountsQuery = useQuery({
    queryKey: ['social-accounts', workspace?.id],
    queryFn: () => socialAccountsApi.list(workspace!.id),
    enabled: !!workspace?.id,
  })
  const working = (accountsQuery.data?.accounts ?? []).filter((a) => !a.needs_reconnect)
  const xLocked = plan.workspaceData?.features.x_publishing === false
  // Only the networks of the chosen accounts get a tab, a preview and a "Needs changes" line.
  const chosen = (accountsQuery.data?.accounts ?? []).filter((a) => selectedAccounts.includes(a.id) && !unusableAccount(a, xLocked))
  const platforms = COMPOSER_PLATFORMS.filter((p) => chosen.some((a) => a.platform === p))
  const source: Source = selectedSource === 'agents' && !agentsOn ? 'write' : selectedSource
  useEffect(() => setSelectedAccounts([]), [workspace?.id])
  const tab: EditorTab = selectedTab === 'advanced' || (selectedTab !== 'original' && platforms.includes(selectedTab)) ? selectedTab : 'original'
  // The text AI tools read and write: the Advanced tab has none of its own.
  const textTab: 'original' | SocialPlatform = tab === 'advanced' ? 'original' : tab
  // What AI tools write for when the original is open.
  const platform: SocialPlatform = textTab === 'original' ? (platforms[0] ?? 'linkedin') : textTab
  // Tags read as names in the original, and as each network shows them in its tab.
  const currentContent = textTab === 'original' ? displayText(state.text) : renderMentions(textTab, resolvePost(state, textTab).posts.join('\n\n'))
  useShortLinkSettings(workspace?.id)
  const user = useAuthStore((store) => store.user)
  const campaignQuery = useQuery({
    queryKey: ['campaign', workspace?.id, activeCampaignId],
    queryFn: () => campaignsApi.get(workspace!.id, activeCampaignId!),
    enabled: !!workspace?.id && !!activeCampaignId,
  })
  // What the link previews can already fill in (the server fills the rest on publish).
  const linkContext = {
    workspaceId: workspace?.id ?? '',
    workspace: workspace?.slug ?? '',
    author: user?.full_name || user?.email.split('@')[0] || '',
    campaign: activeCampaignId ? { id: activeCampaignId, title: campaignQuery.data?.title ?? null } : undefined,
    accounts: working.filter((a) => a.destination !== false),
  }
  useMentionDirectory(workspace?.id, [state.text, ...Object.values(state.versions).flatMap((own) => [own?.text ?? '', ...(own?.replies ?? [])])])

  // The Library files with these ids, measured, by id.
  const loadFiles = useCallback(async (workspaceId: string, ids: string[]) => {
    const files = await Promise.all(ids.map(async (id) => {
      try {
        const media = assetMedia(await assetsApi.get(workspaceId, id))
        const measured = media.url && media.type ? await measureMedia(media.url, media.type) : {}
        return [id, { ...media, ...measured }] as const
      } catch (error) {
        // Only a file that is gone is dropped. Any other failure stops the load,
        // so that saving cannot detach a file that is still there.
        if ((error as { response?: { status?: number } }).response?.status === 404) return null
        throw error
      }
    }))
    return new Map(files.filter((file) => file !== null))
  }, [])

  // Load draft from query param (?draft=<id>) when navigating from Drafts page
  const draftParam = searchParams.get('draft')
  useEffect(() => {
    if (!draftParam || !workspace?.id) return
    let stale = false
    const load = async () => {
      const draft = await draftsApi.get(workspace.id, draftParam)
      const files = await loadFiles(workspace.id, fileIdsIn(draft))
      if (stale) return
      setReviewId(draft.newsletter_account_id ? draft.id : null)
      setState(fromDraftFields(draft, files))
      setTab('original')
      setActiveDraftId(draft.id)
      setStagedDraftIds([])
      setDraftStatus('saved')
      setActiveCampaignId(draft.campaign_id ?? null)
      setSuggestion(liveSuggestion(draft.schedule_suggestion))
    }
    load().catch(() => {
      if (!stale) toast.error('Failed to load draft')
    })
    return () => {
      stale = true
    }
  }, [draftParam, workspace?.id, loadFiles])

  // Agent drafts, one per network, staged as one post: each network's text on
  // its tab, the image the agents attached, and the company accounts on those
  // networks chosen (never personal profiles). The first draft holds the post
  // as it is edited.
  const stage = useCallback(async (drafts: StagedDraft[], campaignId?: string | null) => {
    if (!workspace?.id) return
    const fileIds = [...new Set(drafts.flatMap((draft) => stagedItems(draft).map((item) => item.asset_id)))]
    // Any failure here stops the staging: saving a post staged without its
    // image would take the image off the draft.
    const staged = stageDrafts(drafts, fileIds.length ? await loadFiles(workspace.id, fileIds) : undefined)
    if (!staged.draftIds.length) return
    setState(staged.state)
    setTab('original')
    setActiveDraftId(staged.draftIds[0] ?? null)
    setStagedDraftIds(staged.draftIds)
    setDraftStatus('saved')
    setReviewId(null)
    setSuggestion(null)
    setActiveCampaignId(campaignId ?? null)
    setSource('write')
    const { ids, missing } = companyAccounts(accountsQuery.data?.accounts ?? [], staged.platforms, (a) => !unusableAccount(a as never, xLocked))
    setSelectedAccounts(ids)
    if (missing.length) {
      const names = missing.map((p) => PLATFORM_NAMES[p as SocialPlatform] ?? p).join(', ')
      toast(`No company account on ${names}. Choose one in Publish to and that version shows.`)
    }
  }, [accountsQuery.data, xLocked, workspace?.id, loadFiles])

  // Several drafts from another page (?drafts=id,id), such as an agent run's "Open all".
  const draftsParam = searchParams.get('drafts')
  useEffect(() => {
    if (!draftsParam || draftParam || !workspace?.id || !accountsQuery.data) return
    let stale = false
    Promise.all(draftsParam.split(',').filter(Boolean).slice(0, 10).map((id) => draftsApi.get(workspace.id, id)))
      .then((drafts) => {
        if (stale) return
        return stage(drafts.map((d) => ({
          id: d.id, platform: d.platform ?? null, content: d.content, media_asset_id: d.media_asset_id, media_items: d.media_items,
        })), drafts[0]?.campaign_id)
      })
      .catch(() => {
        if (!stale) toast.error("Those drafts couldn't be loaded.")
      })
    return () => {
      stale = true
    }
    // Staged once per link, when the accounts are known; not again as they refresh.
  }, [draftsParam, draftParam, workspace?.id, !!accountsQuery.data]) // eslint-disable-line react-hooks/exhaustive-deps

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
      setSource('write')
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
    navigator.clipboard.writeText(displayText(currentContent))
    toast.success('Copied to clipboard')
    track('compose_copied', { platform: textTab, length: currentContent.length })
  }

  const handleClear = () => {
    setState(emptyComposer())
    setTab('original')
    setActiveDraftId(null)
    setStagedDraftIds([])
    setActiveCampaignId(null)
    setDraftStatus('unsaved')
  }

  const TAB = 'rounded-none border-b-2 border-transparent px-0 pb-2.5 text-text-secondary data-[state=active]:border-fill-brand data-[state=active]:bg-transparent data-[state=active]:text-text-primary data-[state=active]:shadow-none'
  const usageLine = aiUsageLine(usage)

  const saveButton = <SaveDraftButton status={draftStatus} state={state} onSave={saveDraft} />

  const publish = workspace && (
    <PublishPanel key={workspace.id}
      workspaceId={workspace.id}
      state={state}
      accountsQuery={accountsQuery}
      slot={slot}
      suggestion={draftParam && activeDraftId === draftParam ? suggestion : null}
      campaignId={activeCampaignId}
      actions={saveButton}
      onOpenNetwork={setTab}
      draftIds={[...new Set([activeDraftId, ...stagedDraftIds].filter((id): id is string => !!id))]}
      selected={selectedAccounts}
      onSelectedChange={setSelectedAccounts}
      xLocked={xLocked}
      onLinksChange={(links) => setState((current) => ({ ...current, links }))}
      signoff={plan.workspaceData?.features.remove_olli_signoff === false}
      onPublished={(scheduled, published) => {
        track(scheduled ? 'post_scheduled' : 'post_published', { platforms: published, method: scheduled ? 'schedule' : 'post_now' })
        handleClear()
      }}
    />
  )

  return (
    <div>
      <PageHeader
        title="Compose"
        description={<span role="status">{composeSentence(draftStatus, hasText(state))}</span>}
        action={
          <>
            <Button variant="outline" onClick={() => setIsAIPanelOpen(!isAIPanelOpen)} aria-expanded={isAIPanelOpen}>
              <SparklesIcon className="mr-2 h-4 w-4" aria-hidden />
              {isAIPanelOpen ? 'Hide AI Assist' : 'AI Assist'}
            </Button>
          </>
        }
      />

      {/* Write and the places to start from on top; Publish to, the text, then the network
          tabs (owner feedback, 2026-12-17). The preview folds away to the right. Below 960px
          the preview follows the editor. */}
      <div className="olli-split" data-side-collapsed={previewOpen ? undefined : ''}>
        <div className="olli-split-main space-y-8">
          <Tabs value={source} onValueChange={(value) => setSource(value as Source)} className="w-full min-w-0">
            <TabsList className="h-auto w-full justify-start gap-4 overflow-x-auto rounded-none sm:gap-6 border-b border-border-subtle bg-transparent p-0">
              <TabsTrigger value="write" className={TAB}>Write</TabsTrigger>
              <TabsTrigger value="campaigns" className={TAB}>Campaigns</TabsTrigger>
              <TabsTrigger value="prompts" className={TAB}>Prompts</TabsTrigger>
              <TabsTrigger value="articles" className={TAB}>Latest articles</TabsTrigger>
              {agentsOn && <TabsTrigger value="agents" className={TAB}>Agents</TabsTrigger>}
            </TabsList>
            {/* Kept mounted while hidden, like the article page, so nothing reloads on a tab switch. */}
            <TabsContent value="write" forceMount className="mt-6 space-y-6 data-[state=inactive]:hidden">
              {workspace && (
                <>
                  <AccountPicker key={workspace.id}
                    state={state}
                    accountsQuery={accountsQuery}
                    selected={selectedAccounts}
                    onChange={setSelectedAccounts}
                    xLocked={xLocked}
                    slot={slot}
                    preselect={searchParams.get('accounts') === 'company' ? 'company' : null}
                  />
                  {(!draftParam || activeDraftId === draftParam) && (
                    <DraftLinkImage key={workspace.id + (draftParam ?? '')} workspaceId={workspace.id} state={state} onChange={setState} />
                  )}
                  <PostEditor
                    linkContext={linkContext}
                    workspaceId={workspace.id}
                    state={state}
                    onChange={setState}
                    platforms={platforms}
                    youtubeVisibilities={[...new Set(['private', ...working.filter(a => a.platform === 'youtube').flatMap(a => a.youtube_visibilities ?? [])])]}
                    tab={tab}
                    onTabChange={setTab}
                    onCopy={handleCopy}
                    onClear={handleClear}
                    signoff={plan.workspaceData?.features.remove_olli_signoff === false}
                  />
                  {draftParam && activeDraftId !== draftParam ? null : reviewId && reviewId === activeDraftId ?
                    <div className="flex flex-wrap items-center justify-between gap-3">
                      <p role="status" className="text-sm text-text-secondary">Review only. Publishing and scheduling are disabled for this draft.</p>
                      {saveButton}
                    </div> : publish}
                </>
              )}
            </TabsContent>
            <TabsContent value="campaigns" className="mt-6">
              <CampaignPanel platform={platform} onInsert={handleInsertContent} />
            </TabsContent>
            <TabsContent value="prompts" className="mt-6">
              <PromptsPanel platform={platform} onInsert={(content, draftId) => handleInsertContent(content, draftId)} />
            </TabsContent>
            {agentsOn && (
              <TabsContent value="agents" className="mt-6">
                <AgentsPanel onStage={stage} />
              </TabsContent>
            )}
            {/* Kept mounted while hidden so the article page survives a tab switch. */}
            <TabsContent value="articles" forceMount className="mt-6 data-[state=inactive]:hidden">
              <ArticleGallery
                activeCampaignId={activeCampaignId}
                onArticleSelect={(item: RssFeedItem) => {
                  writeToTab((current) => (current ? `${current}\n\n${item.url}` : item.url))
                  setSource('write')
                  track('compose_article_selected', { feed_item_id: item.id })
                }}
              />
            </TabsContent>
          </Tabs>

          <p className="text-xs text-text-secondary">
            {usageLine ?? (plan.isLoading ? 'Loading AI usage…' : 'AI usage is unavailable.')}
          </p>
        </div>
        {workspace && (previewOpen ? (
          <aside className="olli-split-side lg:sticky lg:top-6" aria-label="Preview">
            <ComposePreview
              linkContext={linkContext}
              workspaceId={workspace.id}
              state={state}
              tab={tab}
              platforms={platforms}
              accounts={chosen.filter((a) => a.destination !== false)}
              signoff={plan.workspaceData?.features.remove_olli_signoff === false}
              onCollapse={() => togglePreview(false)}
            />
          </aside>
        ) : (
          <aside className="olli-split-side" aria-label="Preview">
            <Button type="button" variant="outline" size="sm" onClick={() => togglePreview(true)} aria-expanded={false}
              className="h-auto gap-2 py-2 min-[960px]:flex-col min-[960px]:px-2 min-[960px]:py-3">
              <PanelRightOpen className="h-4 w-4" aria-hidden />
              <span className="min-[960px]:[writing-mode:vertical-rl]">Show preview</span>
            </Button>
          </aside>
        ))}
      </div>

      {/* AI Assist Panel (slide-out overlay) */}
      {isAIPanelOpen && (
        <AIAssistPanel
          isOpen={isAIPanelOpen}
          onClose={() => setIsAIPanelOpen(false)}
          currentContent={displayText(currentContent)}
          platform={platform}
          onInsertContent={handleInsertContent}
          onAppendContent={handleAppendContent}
        />
      )}
    </div>
  )
}
