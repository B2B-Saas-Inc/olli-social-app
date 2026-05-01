import { useState, useCallback, useMemo } from 'react'
import { useQuery, useMutation } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { ChevronLeft } from 'lucide-react'
import { campaignsApi } from '@/api/campaigns'
import { draftsApi } from '@/api/drafts'
import { aiApi } from '@/api/ai'
import type { CampaignGenerateInput, CampaignRecommendation } from '@/api/ai'
import type { Campaign, MessagingSnippet } from '@/types'
import { useWorkspace } from '@/hooks/useWorkspace'
import { apiErrorMessage } from '@/utils/apiError'

const VAR_REGEX = /\{\{\s*([^}]+?)\s*\}\}/g

function extractVariables(text: string): string[] {
  const vars: string[] = []
  let match
  while ((match = VAR_REGEX.exec(text)) !== null) {
    const name = match[1].trim()
    if (!vars.includes(name)) vars.push(name)
  }
  VAR_REGEX.lastIndex = 0
  return vars
}

function substituteVariables(text: string, values: Record<string, string>): string {
  return text.replace(VAR_REGEX, (_, name) => {
    const trimmed = name.trim()
    return values[trimmed] || `{{${trimmed}}}`
  })
}

// -- Types --

interface CampaignPanelProps {
  platform: string
  onInsert: (content: string, draftId?: string, campaignId?: string) => void
}

type View = 'campaigns' | 'snippets' | 'results'

// -- Spinner --

function Spinner() {
  return (
    <div className="flex justify-center py-6">
      <div className="w-6 h-6 border-2 border-indigo-600 border-t-transparent rounded-full animate-spin" />
    </div>
  )
}

// -- Campaign Card (grid-friendly) --

function CampaignCard({
  campaign,
  onClick,
}: {
  campaign: Campaign
  onClick: () => void
}) {
  const snippetCount = campaign.messaging_snippets?.length ?? 0
  return (
    <button
      type="button"
      onClick={onClick}
      className="w-full text-left px-4 py-4 rounded-lg border border-gray-200 hover:border-indigo-300 hover:bg-indigo-50 transition-colors group"
    >
      <div className="flex items-center justify-between gap-2">
        <span className="text-sm font-medium text-gray-900 group-hover:text-indigo-700 truncate">
          {campaign.title}
        </span>
        {snippetCount > 0 && (
          <span className="flex-shrink-0 inline-flex items-center px-2 py-0.5 rounded-full text-xs font-medium bg-indigo-100 text-indigo-700">
            {snippetCount}
          </span>
        )}
      </div>
      {campaign.description && (
        <p className="mt-1 text-xs text-gray-500 line-clamp-2">{campaign.description}</p>
      )}
    </button>
  )
}

// -- Snippet Button --

function SnippetButton({
  snippet,
  selected,
  onClick,
}: {
  snippet: MessagingSnippet
  selected: boolean
  onClick: () => void
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`w-full text-left px-3 py-2.5 rounded-lg border text-sm transition-colors ${
        selected
          ? 'border-indigo-400 bg-indigo-50 text-indigo-800'
          : 'border-gray-200 text-gray-700 hover:border-indigo-300 hover:bg-gray-50'
      }`}
    >
      {snippet.text}
    </button>
  )
}

// -- Recommendation Card --

function RecommendationCard({
  recommendation,
  onUse,
}: {
  recommendation: CampaignRecommendation
  onUse: () => void
}) {
  return (
    <div className="border border-gray-200 rounded-lg p-3 space-y-2">
      <p className="text-sm text-gray-800 whitespace-pre-wrap">{recommendation.content}</p>
      {recommendation.explanation && (
        <p className="text-xs text-gray-500">{recommendation.explanation}</p>
      )}
      <button
        type="button"
        onClick={onUse}
        className="inline-flex items-center px-3 py-1.5 text-xs font-medium rounded-md text-indigo-700 bg-indigo-50 hover:bg-indigo-100 transition-colors"
      >
        Use this
      </button>
    </div>
  )
}

// -- Generation Form --

function GenerationForm({
  campaign,
  snippet,
  platform,
  onInsert,
  onBack,
}: {
  campaign: Campaign
  snippet: MessagingSnippet
  platform: string
  onInsert: (content: string, draftId?: string, campaignId?: string) => void
  onBack: () => void
}) {
  const { workspaceId } = useWorkspace()
  const [isDm, setIsDm] = useState(false)
  const [prompt, setPrompt] = useState('')
  const [varValues, setVarValues] = useState<Record<string, string>>({})
  const [savingIndex, setSavingIndex] = useState<number | null>(null)

  const variables = useMemo(
    () => snippet.variables?.length ? snippet.variables : extractVariables(snippet.text),
    [snippet.text, snippet.variables],
  )

  const resolvedSnippet = useMemo(
    () => variables.length > 0 ? substituteVariables(snippet.text, varValues) : snippet.text,
    [snippet.text, variables, varValues],
  )

  const allVarsFilled = variables.length === 0 || variables.every((v) => varValues[v]?.trim())

  const generateMutation = useMutation({
    mutationFn: (input: CampaignGenerateInput) =>
      aiApi.campaignGenerate(workspaceId, input),
  })

  const handleGenerate = useCallback(() => {
    generateMutation.mutate({
      campaign_id: campaign.id,
      snippet_body: resolvedSnippet,
      is_dm: isDm,
      platform,
      prompt: prompt.trim() || undefined,
    })
  }, [campaign.id, resolvedSnippet, isDm, platform, prompt, generateMutation])

  return (
    <div className="space-y-4 max-w-2xl">
      {/* Selected snippet preview */}
      <div className="px-3 py-2 bg-gray-50 rounded-lg border border-gray-200">
        <p className="text-xs font-medium text-gray-500 mb-1">Selected snippet</p>
        <p className="text-xs text-gray-700 line-clamp-3">{snippet.text}</p>
        <button
          type="button"
          onClick={onBack}
          className="mt-1.5 text-xs text-indigo-600 hover:text-indigo-800 underline"
        >
          Change snippet
        </button>
      </div>

      {/* Variable inputs */}
      {variables.length > 0 && (
        <div className="space-y-2">
          <p className="text-sm font-medium text-gray-700">Fill in variables</p>
          {variables.map((varName) => (
            <div key={varName}>
              <label className="block text-xs font-medium text-gray-500 mb-0.5">
                {`{{${varName}}}`}
              </label>
              <input
                type="text"
                value={varValues[varName] ?? ''}
                onChange={(e) => setVarValues((prev) => ({ ...prev, [varName]: e.target.value }))}
                placeholder={varName}
                className="w-full rounded-md border border-gray-300 px-3 py-1.5 text-sm focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500"
              />
            </div>
          ))}
          {allVarsFilled && (
            <div className="px-3 py-2 bg-indigo-50 rounded-lg border border-indigo-200">
              <p className="text-xs font-medium text-indigo-600 mb-0.5">Preview</p>
              <p className="text-xs text-indigo-800">{resolvedSnippet}</p>
            </div>
          )}
        </div>
      )}

      {/* Post / DM toggle */}
      <div>
        <p className="text-sm font-medium text-gray-700 mb-2">Content type</p>
        <div className="flex gap-2">
          <button
            type="button"
            onClick={() => setIsDm(false)}
            className={`flex-1 py-2 text-sm font-medium rounded-md border transition-colors ${
              !isDm
                ? 'bg-indigo-600 border-indigo-600 text-white'
                : 'border-gray-300 text-gray-600 hover:bg-gray-50'
            }`}
          >
            Post
          </button>
          <button
            type="button"
            onClick={() => setIsDm(true)}
            className={`flex-1 py-2 text-sm font-medium rounded-md border transition-colors ${
              isDm
                ? 'bg-indigo-600 border-indigo-600 text-white'
                : 'border-gray-300 text-gray-600 hover:bg-gray-50'
            }`}
          >
            DM
          </button>
        </div>
      </div>

      {/* Instructions */}
      <div>
        <label htmlFor="campaign-prompt" className="block text-sm font-medium text-gray-700 mb-1">
          Instructions
        </label>
        <textarea
          id="campaign-prompt"
          value={prompt}
          onChange={(e) => setPrompt(e.target.value)}
          placeholder="Optional: any specific instructions for this post..."
          rows={3}
          className="w-full rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500 resize-none"
        />
      </div>

      {/* Generate button */}
      <button
        type="button"
        onClick={handleGenerate}
        disabled={generateMutation.isPending || !allVarsFilled}
        className="w-full inline-flex justify-center items-center px-4 py-2 text-sm font-medium rounded-md text-white bg-indigo-600 hover:bg-indigo-700 disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
      >
        {generateMutation.isPending ? 'Generating...' : 'Generate'}
      </button>

      {/* Loading */}
      {generateMutation.isPending && <Spinner />}

      {/* Error */}
      {generateMutation.error && (
        <div className="rounded-md bg-red-50 p-3">
          <p className="text-sm text-red-700">
            {apiErrorMessage(generateMutation.error, 'Failed to generate. Please try again.')}
          </p>
        </div>
      )}

      {/* Results */}
      {generateMutation.data && (
        <div className="space-y-3">
          <p className="text-xs font-medium text-gray-500 uppercase">Recommendations</p>
          {generateMutation.data.recommendations.map((rec, i) => (
            <RecommendationCard
              key={i}
              recommendation={rec}
              onUse={async () => {
                setSavingIndex(i)
                try {
                  const draft = await draftsApi.create(workspaceId, {
                    content: rec.content,
                    platform,
                    campaign_id: campaign.id,
                  })
                  onInsert(rec.content, draft.id, campaign.id)
                  toast.success('Draft saved')
                } catch {
                  onInsert(rec.content)
                  toast.error('Could not save draft')
                } finally {
                  setSavingIndex(null)
                }
              }}
            />
          ))}
          {savingIndex !== null && (
            <p className="text-xs text-gray-400 animate-pulse">Saving draft...</p>
          )}
          <p className="text-xs text-gray-400">
            Tokens used: {generateMutation.data.tokens_used}
          </p>
        </div>
      )}
    </div>
  )
}

// -- Main Panel (full-width, responsive grid) --

export function CampaignPanel({ platform, onInsert }: CampaignPanelProps) {
  const { workspaceId } = useWorkspace()
  const [view, setView] = useState<View>('campaigns')
  const [selectedCampaign, setSelectedCampaign] = useState<Campaign | null>(null)
  const [selectedSnippet, setSelectedSnippet] = useState<MessagingSnippet | null>(null)

  const campaignsQuery = useQuery({
    queryKey: ['my-campaigns', workspaceId],
    queryFn: () => campaignsApi.list(workspaceId, { my_campaigns: true, per_page: 50 }),
    enabled: !!workspaceId,
  })

  const campaigns = campaignsQuery.data?.campaigns ?? []

  // -- Navigation helpers --

  const handleSelectCampaign = useCallback((campaign: Campaign) => {
    setSelectedCampaign(campaign)
    setSelectedSnippet(null)
    setView('snippets')
  }, [])

  const handleSelectSnippet = useCallback((snippet: MessagingSnippet) => {
    setSelectedSnippet(snippet)
    setView('results')
  }, [])

  const handleBack = useCallback(() => {
    if (view === 'results') {
      setView('snippets')
      setSelectedSnippet(null)
    } else if (view === 'snippets') {
      setView('campaigns')
      setSelectedCampaign(null)
    }
  }, [view])

  const handleBackToSnippets = useCallback(() => {
    setView('snippets')
    setSelectedSnippet(null)
  }, [])

  // -- Header --

  const showBack = view !== 'campaigns'
  const headerTitle =
    view === 'campaigns'
      ? 'Campaigns'
      : view === 'snippets'
        ? selectedCampaign?.title ?? 'Snippets'
        : 'Generate Content'

  return (
    <div className="bg-white rounded-lg border border-gray-200">
      {/* Header */}
      <div className="flex items-center gap-2 px-4 py-3 border-b border-gray-200">
        {showBack && (
          <button
            type="button"
            onClick={handleBack}
            className="p-1 text-gray-400 hover:text-gray-600 rounded-md -ml-1"
            aria-label="Go back"
          >
            <ChevronLeft className="w-4 h-4" />
          </button>
        )}
        <h2 className="text-sm font-semibold text-gray-900 truncate">{headerTitle}</h2>
      </div>

      {/* Content */}
      <div className="p-4">

        {/* Campaign list view -- responsive grid */}
        {view === 'campaigns' && (
          <div>
            {campaignsQuery.isLoading && <Spinner />}

            {campaignsQuery.error && (
              <div className="rounded-md bg-red-50 p-3">
                <p className="text-sm text-red-700">Failed to load campaigns.</p>
              </div>
            )}

            {!campaignsQuery.isLoading && !campaignsQuery.error && campaigns.length === 0 && (
              <p className="text-sm text-gray-500 text-center py-6">No active campaigns</p>
            )}

            <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">
              {campaigns.map((campaign) => (
                <CampaignCard
                  key={campaign.id}
                  campaign={campaign}
                  onClick={() => handleSelectCampaign(campaign)}
                />
              ))}
            </div>
          </div>
        )}

        {/* Snippet list view */}
        {view === 'snippets' && selectedCampaign && (
          <div className="space-y-2 max-w-2xl">
            {(!selectedCampaign.messaging_snippets ||
              selectedCampaign.messaging_snippets.length === 0) ? (
              <p className="text-sm text-gray-500 text-center py-6">No snippets available</p>
            ) : (
              <>
                <p className="text-xs text-gray-500 mb-3">
                  Select a snippet to generate content from
                </p>
                {selectedCampaign.messaging_snippets.map((snippet, i) => (
                  <SnippetButton
                    key={i}
                    snippet={snippet}
                    selected={selectedSnippet?.text === snippet.text}
                    onClick={() => handleSelectSnippet(snippet)}
                  />
                ))}
              </>
            )}
          </div>
        )}

        {/* Generation form + results view */}
        {view === 'results' && selectedCampaign && selectedSnippet && (
          <GenerationForm
            campaign={selectedCampaign}
            snippet={selectedSnippet}
            platform={platform}
            onInsert={onInsert}
            onBack={handleBackToSnippets}
          />
        )}
      </div>
    </div>
  )
}
