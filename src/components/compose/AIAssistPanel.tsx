import { useState, useCallback } from 'react'
import toast from 'react-hot-toast'
import {
  useGeneratePost,
  useImprovePost,
  usePostVariations,
  useHashtagSuggestions,
  useAnalyzePost,
} from '@/hooks/useAI'
import { draftsApi } from '@/api/drafts'
import { useWorkspace } from '@/hooks/useWorkspace'
import { apiErrorMessage } from '@/utils/apiError'

// ── Types ──

type TabId = 'generate' | 'improve' | 'variations' | 'hashtags' | 'analyze'

interface AIAssistPanelProps {
  isOpen: boolean
  onClose: () => void
  currentContent: string
  platform: string
  onInsertContent: (content: string, draftId?: string) => void
  onAppendContent: (content: string) => void
}

// ── Tab Button ──

function TabButton({
  label,
  active,
  onClick,
}: {
  label: string
  active: boolean
  onClick: () => void
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      className={`px-3 py-2 text-sm font-medium rounded-md transition-colors ${
        active ? 'bg-fill-selected text-text-link' : 'text-text-secondary hover:text-text-primary hover:bg-surface-muted'
      }`}
    >
      {label}
    </button>
  )
}

// ── Skeleton Loader ──

function Skeleton({ lines = 3 }: { lines?: number }) {
  return (
    <div className="animate-pulse space-y-3">
      {Array.from({ length: lines }).map((_, i) => (
        <div
          key={i}
          className="h-4 bg-surface-skeleton rounded"
          style={{ width: `${85 - i * 10}%` }}
        />
      ))}
    </div>
  )
}

// ── Error Display ──

function ErrorMessage({ message, onRetry }: { message: string; onRetry?: () => void }) {
  return (
    <div className="rounded-md bg-status-negative-subtle p-4">
      <div className="flex">
        <div className="flex-1">
          <p className="text-sm text-status-negative-text">{message}</p>
        </div>
        {onRetry && (
          <button
            type="button"
            onClick={onRetry}
            className="ml-3 text-sm font-medium text-status-negative-text hover:text-status-negative-text underline"
          >
            Retry
          </button>
        )}
      </div>
    </div>
  )
}

// ── Result Card ──

function ResultCard({
  content,
  onInsert,
  label,
}: {
  content: string
  onInsert: () => void
  label?: string
}) {
  return (
    <div className="border border-border-subtle rounded-lg p-4 space-y-3">
      {label && <p className="text-xs font-medium text-text-secondary uppercase">{label}</p>}
      <p className="text-sm text-text-primary whitespace-pre-wrap">{content}</p>
      <button
        type="button"
        onClick={onInsert}
        className="inline-flex items-center px-3 py-1.5 text-xs font-medium rounded-md text-text-link bg-fill-brand-subtle hover:bg-fill-selected transition-colors"
      >
        Insert
      </button>
    </div>
  )
}

// ── Generate Tab ──

function GenerateTab({
  platform,
  onInsert,
}: {
  platform: string
  onInsert: (content: string, draftId?: string) => void
}) {
  const { workspaceId } = useWorkspace()
  const [topic, setTopic] = useState('')
  const [tone, setTone] = useState('natural')
  const [length, setLength] = useState('medium')
  const generateMutation = useGeneratePost()

  const handleInsertWithDraft = useCallback(async (content: string) => {
    try {
      const draft = await draftsApi.create(workspaceId, { content, platform })
      onInsert(content, draft.id)
      toast.success('Draft saved')
    } catch {
      onInsert(content)
    }
  }, [workspaceId, platform, onInsert])

  const handleGenerate = useCallback(() => {
    if (!topic.trim()) return
    generateMutation.mutate({ platform, topic, tone, length })
  }, [platform, topic, tone, length, generateMutation])

  return (
    <div className="space-y-4">
      <div>
        <label htmlFor="ai-topic" className="block text-sm font-medium text-text-primary mb-1">
          Topic
        </label>
        <textarea
          id="ai-topic"
          value={topic}
          onChange={(e) => setTopic(e.target.value)}
          placeholder="What should the post be about?"
          rows={3}
          className="w-full rounded-md border border-border-default px-3 py-2 text-sm focus:border-fill-brand focus:ring-1 focus:ring-focus-ring"
        />
      </div>

      <div className="grid grid-cols-2 gap-3">
        <div>
          <label htmlFor="ai-tone" className="block text-sm font-medium text-text-primary mb-1">
            Tone
          </label>
          <select
            id="ai-tone"
            value={tone}
            onChange={(e) => setTone(e.target.value)}
            className="w-full rounded-md border border-border-default px-3 py-2 text-sm focus:border-fill-brand focus:ring-1 focus:ring-focus-ring"
          >
            <option value="natural">Natural</option>
            <option value="professional">Professional</option>
            <option value="casual">Casual</option>
            <option value="witty">Witty</option>
            <option value="inspirational">Inspirational</option>
            <option value="educational">Educational</option>
            <option value="storytelling">Storytelling</option>
          </select>
        </div>
        <div>
          <label htmlFor="ai-length" className="block text-sm font-medium text-text-primary mb-1">
            Length
          </label>
          <select
            id="ai-length"
            value={length}
            onChange={(e) => setLength(e.target.value)}
            className="w-full rounded-md border border-border-default px-3 py-2 text-sm focus:border-fill-brand focus:ring-1 focus:ring-focus-ring"
          >
            <option value="short">Short</option>
            <option value="medium">Medium</option>
            <option value="long">Long</option>
          </select>
        </div>
      </div>

      <button
        type="button"
        onClick={handleGenerate}
        disabled={!topic.trim() || generateMutation.isPending}
        className="w-full inline-flex justify-center items-center px-4 py-2 text-sm font-medium rounded-md text-text-on-brand bg-fill-brand hover:bg-fill-brand-hover disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
      >
        {generateMutation.isPending ? 'Generating...' : 'Generate Post'}
      </button>

      {generateMutation.isPending && <Skeleton lines={4} />}

      {generateMutation.error && (
        <ErrorMessage
          message={
            apiErrorMessage(generateMutation.error, 'Failed to generate content. Please try again.')
          }
          onRetry={handleGenerate}
        />
      )}

      {generateMutation.data && (
        <div className="space-y-2">
          <ResultCard
            content={generateMutation.data.content}
            onInsert={() => handleInsertWithDraft(generateMutation.data!.content)}
          />
          <p className="text-xs text-text-tertiary">
            Tokens used: {generateMutation.data.tokens_used}
          </p>
        </div>
      )}
    </div>
  )
}

// ── Improve Tab ──

function ImproveTab({
  platform,
  currentContent,
  onInsert,
}: {
  platform: string
  currentContent: string
  onInsert: (content: string, draftId?: string) => void
}) {
  const { workspaceId } = useWorkspace()
  const [instruction, setInstruction] = useState('')
  const improveMutation = useImprovePost()

  const handleInsertWithDraft = useCallback(async (content: string) => {
    try {
      const draft = await draftsApi.create(workspaceId, { content, platform })
      onInsert(content, draft.id)
      toast.success('Draft saved')
    } catch {
      onInsert(content)
    }
  }, [workspaceId, platform, onInsert])

  const handleImprove = useCallback(() => {
    if (!instruction.trim() || !currentContent.trim()) return
    improveMutation.mutate({ content: currentContent, instruction, platform })
  }, [currentContent, instruction, platform, improveMutation])

  const quickInstructions = [
    'Make it more engaging',
    'Add a call to action',
    'Make it shorter and punchier',
    'Add a personal anecdote hook',
    'Make it more data-driven',
  ]

  return (
    <div className="space-y-4">
      {!currentContent.trim() && (
        <div className="rounded-md bg-status-warning-subtle p-3">
          <p className="text-sm text-status-warning-text">
            Write some content first, then use AI to improve it.
          </p>
        </div>
      )}

      <div>
        <label htmlFor="ai-instruction" className="block text-sm font-medium text-text-primary mb-1">
          Improvement Instruction
        </label>
        <textarea
          id="ai-instruction"
          value={instruction}
          onChange={(e) => setInstruction(e.target.value)}
          placeholder="How should the post be improved?"
          rows={2}
          className="w-full rounded-md border border-border-default px-3 py-2 text-sm focus:border-fill-brand focus:ring-1 focus:ring-focus-ring"
        />
      </div>

      <div className="flex flex-wrap gap-2">
        {quickInstructions.map((qi) => (
          <button
            key={qi}
            type="button"
            onClick={() => setInstruction(qi)}
            className="px-2.5 py-1 text-xs font-medium rounded-full border border-border-default text-text-secondary hover:bg-surface-canvas transition-colors"
          >
            {qi}
          </button>
        ))}
      </div>

      <button
        type="button"
        onClick={handleImprove}
        disabled={!instruction.trim() || !currentContent.trim() || improveMutation.isPending}
        className="w-full inline-flex justify-center items-center px-4 py-2 text-sm font-medium rounded-md text-text-on-brand bg-fill-brand hover:bg-fill-brand-hover disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
      >
        {improveMutation.isPending ? 'Improving...' : 'Improve Post'}
      </button>

      {improveMutation.isPending && <Skeleton lines={4} />}

      {improveMutation.error && (
        <ErrorMessage
          message={
            (improveMutation.error as Error).message || 'Failed to improve content. Please try again.'
          }
          onRetry={handleImprove}
        />
      )}

      {improveMutation.data && (
        <ResultCard
          content={improveMutation.data.content}
          onInsert={() => handleInsertWithDraft(improveMutation.data!.content)}
        />
      )}
    </div>
  )
}

// ── Variations Tab ──

function VariationsTab({
  platform,
  currentContent,
  onInsert,
}: {
  platform: string
  currentContent: string
  onInsert: (content: string, draftId?: string) => void
}) {
  const { workspaceId } = useWorkspace()
  const [count, setCount] = useState(3)
  const variationsMutation = usePostVariations()

  const handleInsertWithDraft = useCallback(async (content: string) => {
    try {
      const draft = await draftsApi.create(workspaceId, { content, platform })
      onInsert(content, draft.id)
      toast.success('Draft saved')
    } catch {
      onInsert(content)
    }
  }, [workspaceId, platform, onInsert])

  const handleGenerate = useCallback(() => {
    if (!currentContent.trim()) return
    variationsMutation.mutate({ content: currentContent, count, platform })
  }, [currentContent, count, platform, variationsMutation])

  return (
    <div className="space-y-4">
      {!currentContent.trim() && (
        <div className="rounded-md bg-status-warning-subtle p-3">
          <p className="text-sm text-status-warning-text">
            Write some content first, then generate variations.
          </p>
        </div>
      )}

      <div>
        <label htmlFor="ai-count" className="block text-sm font-medium text-text-primary mb-1">
          Number of Variations
        </label>
        <select
          id="ai-count"
          value={count}
          onChange={(e) => setCount(Number(e.target.value))}
          className="w-full rounded-md border border-border-default px-3 py-2 text-sm focus:border-fill-brand focus:ring-1 focus:ring-focus-ring"
        >
          <option value={2}>2 variations</option>
          <option value={3}>3 variations</option>
          <option value={4}>4 variations</option>
          <option value={5}>5 variations</option>
        </select>
      </div>

      <button
        type="button"
        onClick={handleGenerate}
        disabled={!currentContent.trim() || variationsMutation.isPending}
        className="w-full inline-flex justify-center items-center px-4 py-2 text-sm font-medium rounded-md text-text-on-brand bg-fill-brand hover:bg-fill-brand-hover disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
      >
        {variationsMutation.isPending ? 'Generating...' : 'Generate Variations'}
      </button>

      {variationsMutation.isPending && <Skeleton lines={6} />}

      {variationsMutation.error && (
        <ErrorMessage
          message={
            (variationsMutation.error as Error).message ||
            apiErrorMessage(variationsMutation.error, 'Failed to generate variations. Please try again.')
          }
          onRetry={handleGenerate}
        />
      )}

      {variationsMutation.data && (
        <div className="space-y-3">
          {variationsMutation.data.variations.map((v, i) => (
            <ResultCard
              key={i}
              content={v.content}
              onInsert={() => handleInsertWithDraft(v.content)}
              label={`Variation ${i + 1}`}
            />
          ))}
        </div>
      )}
    </div>
  )
}

// ── Hashtags Tab ──

function HashtagsTab({
  platform,
  currentContent,
  onAppend,
}: {
  platform: string
  currentContent: string
  onAppend: (content: string) => void
}) {
  const [selectedTags, setSelectedTags] = useState<Set<string>>(new Set())
  const hashtagsMutation = useHashtagSuggestions()

  const handleGenerate = useCallback(() => {
    if (!currentContent.trim()) return
    setSelectedTags(new Set())
    hashtagsMutation.mutate({ content: currentContent, platform })
  }, [currentContent, platform, hashtagsMutation])

  const toggleTag = useCallback((tag: string) => {
    setSelectedTags((prev) => {
      const next = new Set(prev)
      if (next.has(tag)) {
        next.delete(tag)
      } else {
        next.add(tag)
      }
      return next
    })
  }, [])

  const handleInsertSelected = useCallback(() => {
    if (selectedTags.size === 0) return
    const tagsText = '\n\n' + Array.from(selectedTags).join(' ')
    onAppend(tagsText)
  }, [selectedTags, onAppend])

  return (
    <div className="space-y-4">
      {!currentContent.trim() && (
        <div className="rounded-md bg-status-warning-subtle p-3">
          <p className="text-sm text-status-warning-text">
            Write some content first to get hashtag suggestions.
          </p>
        </div>
      )}

      <button
        type="button"
        onClick={handleGenerate}
        disabled={!currentContent.trim() || hashtagsMutation.isPending}
        className="w-full inline-flex justify-center items-center px-4 py-2 text-sm font-medium rounded-md text-text-on-brand bg-fill-brand hover:bg-fill-brand-hover disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
      >
        {hashtagsMutation.isPending ? 'Analyzing...' : 'Suggest Hashtags'}
      </button>

      {hashtagsMutation.isPending && <Skeleton lines={2} />}

      {hashtagsMutation.error && (
        <ErrorMessage
          message={
            apiErrorMessage(hashtagsMutation.error, 'Failed to generate hashtags. Please try again.')
          }
          onRetry={handleGenerate}
        />
      )}

      {hashtagsMutation.data && (
        <div className="space-y-3">
          <div className="flex flex-wrap gap-2">
            {hashtagsMutation.data.hashtags.map((tag) => (
              <button
                key={tag}
                type="button"
                onClick={() => toggleTag(tag)}
                className={`px-3 py-1.5 text-sm rounded-full border transition-colors ${
                  selectedTags.has(tag)
                    ? 'bg-fill-selected border-border-brand-subtle text-text-link'
                    : 'bg-surface-raised border-border-default text-text-primary hover:bg-surface-canvas'
                }`}
              >
                {tag}
              </button>
            ))}
          </div>

          {selectedTags.size > 0 && (
            <button
              type="button"
              onClick={handleInsertSelected}
              className="w-full inline-flex justify-center items-center px-4 py-2 text-sm font-medium rounded-md text-text-link bg-fill-brand-subtle hover:bg-fill-selected transition-colors"
            >
              Append {selectedTags.size} hashtag{selectedTags.size !== 1 ? 's' : ''} to post
            </button>
          )}
        </div>
      )}
    </div>
  )
}

// ── Analyze Tab ──

function AnalyzeTab({
  platform,
  currentContent,
}: {
  platform: string
  currentContent: string
}) {
  const analyzeMutation = useAnalyzePost()

  const handleAnalyze = useCallback(() => {
    if (!currentContent.trim()) return
    analyzeMutation.mutate({ content: currentContent, platform })
  }, [currentContent, platform, analyzeMutation])

  const getScoreColor = (score: number) => {
    if (score >= 80) return 'text-status-positive-text'
    if (score >= 60) return 'text-status-warning-text'
    return 'text-status-negative-text'
  }

  const getScoreBarColor = (score: number) => {
    if (score >= 80) return 'bg-status-positive-fill'
    if (score >= 60) return 'bg-status-warning-icon'
    return 'bg-status-negative-fill'
  }

  return (
    <div className="space-y-4">
      {!currentContent.trim() && (
        <div className="rounded-md bg-status-warning-subtle p-3">
          <p className="text-sm text-status-warning-text">
            Write some content first to analyze its effectiveness.
          </p>
        </div>
      )}

      <button
        type="button"
        onClick={handleAnalyze}
        disabled={!currentContent.trim() || analyzeMutation.isPending}
        className="w-full inline-flex justify-center items-center px-4 py-2 text-sm font-medium rounded-md text-text-on-brand bg-fill-brand hover:bg-fill-brand-hover disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
      >
        {analyzeMutation.isPending ? 'Analyzing...' : 'Analyze Post'}
      </button>

      {analyzeMutation.isPending && <Skeleton lines={5} />}

      {analyzeMutation.error && (
        <ErrorMessage
          message={
            (analyzeMutation.error as Error).message || 'Failed to analyze post. Please try again.'
          }
          onRetry={handleAnalyze}
        />
      )}

      {analyzeMutation.data && (
        <div className="space-y-4">
          {/* Score */}
          <div className="text-center">
            <p className={`text-4xl font-bold ${getScoreColor(analyzeMutation.data.score)}`}>
              {analyzeMutation.data.score}
            </p>
            <p className="text-sm text-text-secondary mt-1">out of 100</p>
            <div className="w-full bg-surface-skeleton rounded-full h-2 mt-3">
              <div
                className={`h-2 rounded-full transition-all ${getScoreBarColor(analyzeMutation.data.score)}`}
                style={{ width: `${analyzeMutation.data.score}%` }}
              />
            </div>
          </div>

          {/* Strengths */}
          {analyzeMutation.data.strengths.length > 0 && (
            <div>
              <h4 className="text-sm font-medium text-status-positive-text mb-2">Strengths</h4>
              <ul className="space-y-1.5">
                {analyzeMutation.data.strengths.map((s, i) => (
                  <li key={i} className="flex items-start gap-2 text-sm text-text-primary">
                    <span className="text-status-positive-text mt-0.5 flex-shrink-0">+</span>
                    {s}
                  </li>
                ))}
              </ul>
            </div>
          )}

          {/* Suggestions */}
          {analyzeMutation.data.suggestions.length > 0 && (
            <div>
              <h4 className="text-sm font-medium text-status-warning-text mb-2">Suggestions</h4>
              <ul className="space-y-1.5">
                {analyzeMutation.data.suggestions.map((s, i) => (
                  <li key={i} className="flex items-start gap-2 text-sm text-text-primary">
                    <span className="text-status-warning-text mt-0.5 flex-shrink-0">*</span>
                    {s}
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>
      )}
    </div>
  )
}

// ── Main Panel ──

export function AIAssistPanel({
  isOpen,
  onClose,
  currentContent,
  platform,
  onInsertContent,
  onAppendContent,
}: AIAssistPanelProps) {
  const [activeTab, setActiveTab] = useState<TabId>('generate')

  if (!isOpen) return null

  return (
    <div className="fixed inset-y-0 right-0 z-50 flex">
      {/* Backdrop */}
      <div className="fixed inset-0 bg-surface-backdrop/20 transition-opacity" onClick={onClose} />

      {/* Panel */}
      <div className="relative w-96 bg-surface-raised shadow-xl flex flex-col ml-auto">
        {/* Header */}
        <div className="flex items-center justify-between px-4 py-3 border-b border-border-subtle">
          <h2 className="text-lg font-semibold text-text-primary">AI Assist</h2>
          <button
            type="button"
            onClick={onClose}
            className="p-1 text-text-tertiary hover:text-text-secondary rounded-md"
          >
            <svg className="w-5 h-5" fill="none" stroke="currentColor" viewBox="0 0 24 24">
              <path strokeLinecap="round" strokeLinejoin="round" strokeWidth={2} d="M6 18L18 6M6 6l12 12" />
            </svg>
          </button>
        </div>

        {/* Tabs */}
        <div className="flex gap-1 px-4 py-2 border-b border-border-subtle overflow-x-auto">
          <TabButton label="Generate"   active={activeTab === 'generate'}   onClick={() => setActiveTab('generate')} />
          <TabButton label="Improve"    active={activeTab === 'improve'}    onClick={() => setActiveTab('improve')} />
          <TabButton label="Variations" active={activeTab === 'variations'} onClick={() => setActiveTab('variations')} />
          <TabButton label="Hashtags"   active={activeTab === 'hashtags'}   onClick={() => setActiveTab('hashtags')} />
          <TabButton label="Analyze"    active={activeTab === 'analyze'}    onClick={() => setActiveTab('analyze')} />
        </div>

        {/* Tab Content */}
        <div className="flex-1 overflow-y-auto p-4">
          {activeTab === 'generate' && (
            <GenerateTab platform={platform} onInsert={(content, draftId) => onInsertContent(content, draftId)} />
          )}
          {activeTab === 'improve' && (
            <ImproveTab
              platform={platform}
              currentContent={currentContent}
              onInsert={(content, draftId) => onInsertContent(content, draftId)}
            />
          )}
          {activeTab === 'variations' && (
            <VariationsTab
              platform={platform}
              currentContent={currentContent}
              onInsert={(content, draftId) => onInsertContent(content, draftId)}
            />
          )}
          {activeTab === 'hashtags' && (
            <HashtagsTab
              platform={platform}
              currentContent={currentContent}
              onAppend={onAppendContent}
            />
          )}
          {activeTab === 'analyze' && (
            <AnalyzeTab platform={platform} currentContent={currentContent} />
          )}
        </div>
      </div>
    </div>
  )
}
