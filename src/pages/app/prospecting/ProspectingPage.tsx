import { useState, useCallback } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useDebounce } from '@/hooks/useDebounce'
import { usePagination } from '@/hooks/usePagination'
import { pixelApi } from '@/api/pixel'
import type { PixelConfig, VisitorSession } from '@/types'

type ProspectingTab = 'visitors' | 'pixel-setup'

// ── Pixel Setup Tab ──

function PixelSetupTab({ workspaceId }: { workspaceId: string }) {
  const queryClient = useQueryClient()
  const [newDomain, setNewDomain] = useState('')
  const [selectedConfigId, setSelectedConfigId] = useState<string | null>(null)
  const [copiedSnippet, setCopiedSnippet] = useState(false)

  const configsQuery = useQuery({
    queryKey: ['pixel-configs', workspaceId],
    queryFn: () => pixelApi.listConfigs(workspaceId),
    enabled: !!workspaceId,
  })

  const snippetQuery = useQuery({
    queryKey: ['pixel-snippet', workspaceId, selectedConfigId],
    queryFn: () => pixelApi.getSnippet(workspaceId, selectedConfigId!),
    enabled: !!workspaceId && !!selectedConfigId,
  })

  const createMutation = useMutation({
    mutationFn: (domain: string) => pixelApi.createConfig(workspaceId, { domain }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['pixel-configs', workspaceId] })
      setNewDomain('')
    },
  })

  const deleteMutation = useMutation({
    mutationFn: (configId: string) => pixelApi.deleteConfig(workspaceId, configId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['pixel-configs', workspaceId] })
      if (selectedConfigId) setSelectedConfigId(null)
    },
  })

  const handleCreate = useCallback(() => {
    if (!newDomain.trim()) return
    createMutation.mutate(newDomain.trim())
  }, [newDomain, createMutation])

  const handleCopySnippet = useCallback(async () => {
    if (!snippetQuery.data?.snippet) return
    try {
      await navigator.clipboard.writeText(snippetQuery.data.snippet)
      setCopiedSnippet(true)
      setTimeout(() => setCopiedSnippet(false), 2000)
    } catch {
      // Fallback for older browsers
      const textarea = document.createElement('textarea')
      textarea.value = snippetQuery.data.snippet
      document.body.appendChild(textarea)
      textarea.select()
      document.execCommand('copy')
      document.body.removeChild(textarea)
      setCopiedSnippet(true)
      setTimeout(() => setCopiedSnippet(false), 2000)
    }
  }, [snippetQuery.data])

  const configs = configsQuery.data || []

  return (
    <div className="space-y-6">
      {/* Create New Pixel */}
      <div className="bg-white border border-gray-200 rounded-lg p-6">
        <h3 className="text-base font-semibold text-gray-900 mb-4">Add Tracking Pixel</h3>
        <p className="text-sm text-gray-500 mb-4">
          Enter the domain where you want to track visitor activity. The pixel will record
          page views and help identify potential leads visiting your website.
        </p>
        <div className="flex gap-3">
          <input
            type="text"
            value={newDomain}
            onChange={(e) => setNewDomain(e.target.value)}
            placeholder="example.com"
            className="flex-1 rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500"
            onKeyDown={(e) => {
              if (e.key === 'Enter') handleCreate()
            }}
          />
          <button
            type="button"
            onClick={handleCreate}
            disabled={!newDomain.trim() || createMutation.isPending}
            className="inline-flex items-center px-4 py-2 text-sm font-medium rounded-md text-white bg-indigo-600 hover:bg-indigo-700 disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
          >
            {createMutation.isPending ? 'Creating...' : 'Add Pixel'}
          </button>
        </div>
        {createMutation.error && (
          <p className="mt-2 text-sm text-red-600">
            {(createMutation.error as Error).message || 'Failed to create pixel config'}
          </p>
        )}
      </div>

      {/* Existing Pixels */}
      {configs.length > 0 && (
        <div className="bg-white border border-gray-200 rounded-lg divide-y divide-gray-200">
          <div className="px-6 py-4">
            <h3 className="text-base font-semibold text-gray-900">Your Pixels</h3>
          </div>
          {configs.map((config: PixelConfig) => (
            <div key={config.id} className="px-6 py-4">
              <div className="flex items-center justify-between">
                <div className="flex items-center gap-3">
                  <div
                    className={`w-2 h-2 rounded-full ${
                      config.is_active ? 'bg-green-500' : 'bg-gray-400'
                    }`}
                  />
                  <div>
                    <p className="text-sm font-medium text-gray-900">{config.domain}</p>
                    <p className="text-xs text-gray-500 font-mono">{config.pixel_id}</p>
                  </div>
                </div>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() =>
                      setSelectedConfigId(
                        selectedConfigId === config.id ? null : config.id
                      )
                    }
                    className="inline-flex items-center px-3 py-1.5 text-xs font-medium rounded-md text-indigo-700 bg-indigo-50 hover:bg-indigo-100 transition-colors"
                  >
                    {selectedConfigId === config.id ? 'Hide Snippet' : 'Get Snippet'}
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      if (window.confirm('Are you sure you want to delete this pixel?')) {
                        deleteMutation.mutate(config.id)
                      }
                    }}
                    disabled={deleteMutation.isPending}
                    className="inline-flex items-center px-3 py-1.5 text-xs font-medium rounded-md text-red-700 bg-red-50 hover:bg-red-100 transition-colors"
                  >
                    Delete
                  </button>
                </div>
              </div>

              {/* Snippet Display */}
              {selectedConfigId === config.id && snippetQuery.data && (
                <div className="mt-4 space-y-3">
                  <div className="relative">
                    <pre className="bg-gray-900 text-green-400 text-xs rounded-lg p-4 overflow-x-auto whitespace-pre-wrap">
                      {snippetQuery.data.snippet}
                    </pre>
                    <button
                      type="button"
                      onClick={handleCopySnippet}
                      className="absolute top-2 right-2 inline-flex items-center px-2 py-1 text-xs font-medium rounded-md text-gray-300 bg-gray-700 hover:bg-gray-600 transition-colors"
                    >
                      {copiedSnippet ? 'Copied!' : 'Copy'}
                    </button>
                  </div>
                  <div className="bg-blue-50 border border-blue-200 rounded-lg p-4">
                    <h4 className="text-sm font-medium text-blue-900 mb-2">Setup Instructions</h4>
                    <ol className="text-sm text-blue-800 space-y-1.5 list-decimal list-inside">
                      <li>Copy the tracking snippet above</li>
                      <li>
                        Paste it into the <code className="bg-blue-100 px-1 rounded">&lt;head&gt;</code> section of every page on{' '}
                        <strong>{config.domain}</strong>
                      </li>
                      <li>The pixel will automatically track page views from visitors</li>
                      <li>
                        To identify visitors, call{' '}
                        <code className="bg-blue-100 px-1 rounded">
                          {"olli('identify', { email: '...', company: '...' })"}
                        </code>
                      </li>
                      <li>View tracked visitors in the Visitors tab</li>
                    </ol>
                  </div>
                </div>
              )}
              {selectedConfigId === config.id && snippetQuery.isLoading && (
                <div className="mt-4 animate-pulse">
                  <div className="h-32 bg-gray-200 rounded-lg" />
                </div>
              )}
            </div>
          ))}
        </div>
      )}

      {/* Empty State */}
      {configs.length === 0 && !configsQuery.isLoading && (
        <div className="text-center py-12 bg-white border border-gray-200 rounded-lg">
          <svg
            className="mx-auto h-12 w-12 text-gray-400"
            fill="none"
            stroke="currentColor"
            viewBox="0 0 24 24"
          >
            <path
              strokeLinecap="round"
              strokeLinejoin="round"
              strokeWidth={1.5}
              d="M3.75 3v11.25A2.25 2.25 0 006 16.5h2.25M3.75 3h-1.5m1.5 0h16.5m0 0h1.5m-1.5 0v11.25A2.25 2.25 0 0118 16.5h-2.25m-7.5 0h7.5m-7.5 0l-1 3m8.5-3l1 3m0 0l.5 1.5m-.5-1.5h-9.5m0 0l-.5 1.5"
            />
          </svg>
          <h3 className="mt-3 text-sm font-semibold text-gray-900">No tracking pixels</h3>
          <p className="mt-1 text-sm text-gray-500">
            Add a tracking pixel to start monitoring website visitors.
          </p>
        </div>
      )}
    </div>
  )
}

// ── Visitors Tab ──

function VisitorsTab({ workspaceId }: { workspaceId: string }) {
  const queryClient = useQueryClient()
  const [enrichedFilter, setEnrichedFilter] = useState<'all' | 'true' | 'false'>('all')
  const [searchInput, setSearchInput] = useState('')
  const debouncedSearch = useDebounce(searchInput, 300)
  const { page, perPage, nextPage, prevPage, goToPage } = usePagination({ initialPerPage: 25 })

  const filters = {
    ...(enrichedFilter !== 'all' ? { enriched: enrichedFilter } : {}),
    ...(debouncedSearch ? { search: debouncedSearch } : {}),
    page,
    per_page: perPage,
  }

  const visitorsQuery = useQuery({
    queryKey: ['visitors', workspaceId, filters],
    queryFn: () => pixelApi.listVisitors(workspaceId, filters),
    enabled: !!workspaceId,
  })

  const enrichMutation = useMutation({
    mutationFn: (visitorId: string) => pixelApi.enrichVisitor(workspaceId, visitorId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['visitors', workspaceId] })
    },
  })

  const visitors = visitorsQuery.data?.visitors || []
  const meta = visitorsQuery.data?.meta
  const hasPixels = true // Assume we have pixels; the parent page handles the empty state

  const formatDate = (dateStr: string | null) => {
    if (!dateStr) return '-'
    const d = new Date(dateStr)
    return d.toLocaleDateString('en-US', {
      month: 'short',
      day: 'numeric',
      year: 'numeric',
      hour: '2-digit',
      minute: '2-digit',
    })
  }

  if (!hasPixels) {
    return (
      <div className="text-center py-12 bg-white border border-gray-200 rounded-lg">
        <h3 className="text-sm font-semibold text-gray-900">Set up a pixel first</h3>
        <p className="mt-1 text-sm text-gray-500">
          Go to the Pixel Setup tab to add a tracking pixel to your website.
        </p>
      </div>
    )
  }

  return (
    <div className="space-y-4">
      {/* Filters */}
      <div className="flex items-center gap-3">
        <input
          type="text"
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
          placeholder="Search by email, company, or visitor ID..."
          className="flex-1 rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500"
        />
        <select
          value={enrichedFilter}
          onChange={(e) => setEnrichedFilter(e.target.value as 'all' | 'true' | 'false')}
          className="rounded-md border border-gray-300 px-3 py-2 text-sm focus:border-indigo-500 focus:ring-1 focus:ring-indigo-500"
        >
          <option value="all">All Visitors</option>
          <option value="true">Enriched</option>
          <option value="false">Not Enriched</option>
        </select>
      </div>

      {/* Table */}
      <div className="bg-white border border-gray-200 rounded-lg overflow-hidden">
        <div className="overflow-x-auto">
          <table className="min-w-full divide-y divide-gray-200">
            <thead className="bg-gray-50">
              <tr>
                <th className="px-4 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                  Visitor
                </th>
                <th className="px-4 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                  Company
                </th>
                <th className="px-4 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                  Email
                </th>
                <th className="px-4 py-3 text-center text-xs font-medium text-gray-500 uppercase tracking-wider">
                  Pages
                </th>
                <th className="px-4 py-3 text-left text-xs font-medium text-gray-500 uppercase tracking-wider">
                  Last Seen
                </th>
                <th className="px-4 py-3 text-center text-xs font-medium text-gray-500 uppercase tracking-wider">
                  Status
                </th>
                <th className="px-4 py-3 text-right text-xs font-medium text-gray-500 uppercase tracking-wider">
                  Actions
                </th>
              </tr>
            </thead>
            <tbody className="divide-y divide-gray-200">
              {visitorsQuery.isLoading && (
                <tr>
                  <td colSpan={7} className="px-4 py-8 text-center text-sm text-gray-500">
                    <div className="animate-pulse flex justify-center">
                      <div className="h-4 w-32 bg-gray-200 rounded" />
                    </div>
                  </td>
                </tr>
              )}

              {!visitorsQuery.isLoading && visitors.length === 0 && (
                <tr>
                  <td colSpan={7} className="px-4 py-8 text-center text-sm text-gray-500">
                    No visitors found matching your filters.
                  </td>
                </tr>
              )}

              {visitors.map((visitor: VisitorSession) => (
                <tr key={visitor.id} className="hover:bg-gray-50">
                  <td className="px-4 py-3">
                    <p className="text-sm font-mono text-gray-700 truncate max-w-[140px]">
                      {visitor.visitor_id}
                    </p>
                  </td>
                  <td className="px-4 py-3">
                    <p className="text-sm text-gray-900">{visitor.company || '-'}</p>
                  </td>
                  <td className="px-4 py-3">
                    <p className="text-sm text-gray-700">{visitor.email || '-'}</p>
                  </td>
                  <td className="px-4 py-3 text-center">
                    <span className="inline-flex items-center px-2 py-0.5 rounded-full text-xs font-medium bg-gray-100 text-gray-700">
                      {visitor.page_view_count}
                    </span>
                  </td>
                  <td className="px-4 py-3">
                    <p className="text-sm text-gray-500">{formatDate(visitor.last_seen_at)}</p>
                  </td>
                  <td className="px-4 py-3 text-center">
                    {visitor.enriched ? (
                      <span className="inline-flex items-center px-2 py-0.5 rounded-full text-xs font-medium bg-green-100 text-green-700">
                        Enriched
                      </span>
                    ) : (
                      <span className="inline-flex items-center px-2 py-0.5 rounded-full text-xs font-medium bg-gray-100 text-gray-500">
                        Unknown
                      </span>
                    )}
                  </td>
                  <td className="px-4 py-3 text-right">
                    <div className="flex items-center justify-end gap-2">
                      {visitor.linkedin_url && (
                        <a
                          href={visitor.linkedin_url}
                          target="_blank"
                          rel="noopener noreferrer"
                          className="inline-flex items-center px-2 py-1 text-xs font-medium rounded-md text-blue-700 bg-blue-50 hover:bg-blue-100 transition-colors"
                        >
                          LinkedIn
                        </a>
                      )}
                      {!visitor.enriched && (
                        <button
                          type="button"
                          onClick={() => enrichMutation.mutate(visitor.id)}
                          disabled={enrichMutation.isPending}
                          className="inline-flex items-center px-2 py-1 text-xs font-medium rounded-md text-indigo-700 bg-indigo-50 hover:bg-indigo-100 disabled:opacity-50 transition-colors"
                        >
                          Enrich
                        </button>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>

        {/* Pagination */}
        {meta && meta.total_pages > 1 && (
          <div className="px-4 py-3 border-t border-gray-200 flex items-center justify-between bg-gray-50">
            <p className="text-sm text-gray-500">
              Showing page {meta.page} of {meta.total_pages} ({meta.total_count} visitors)
            </p>
            <div className="flex items-center gap-2">
              <button
                type="button"
                onClick={prevPage}
                disabled={page <= 1}
                className="inline-flex items-center px-3 py-1.5 text-xs font-medium rounded-md border border-gray-300 text-gray-700 bg-white hover:bg-gray-50 disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
              >
                Previous
              </button>
              {Array.from({ length: Math.min(5, meta.total_pages) }, (_, i) => {
                const pageNum = i + 1
                return (
                  <button
                    key={pageNum}
                    type="button"
                    onClick={() => goToPage(pageNum)}
                    className={`inline-flex items-center px-3 py-1.5 text-xs font-medium rounded-md transition-colors ${
                      page === pageNum
                        ? 'bg-indigo-600 text-white'
                        : 'border border-gray-300 text-gray-700 bg-white hover:bg-gray-50'
                    }`}
                  >
                    {pageNum}
                  </button>
                )
              })}
              <button
                type="button"
                onClick={nextPage}
                disabled={page >= meta.total_pages}
                className="inline-flex items-center px-3 py-1.5 text-xs font-medium rounded-md border border-gray-300 text-gray-700 bg-white hover:bg-gray-50 disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
              >
                Next
              </button>
            </div>
          </div>
        )}
      </div>
    </div>
  )
}

// ── Main Page ──

export default function ProspectingPage() {
  const { workspace, workspaceId } = useWorkspace()
  const [activeTab, setActiveTab] = useState<ProspectingTab>('visitors')

  return (
    <div className="flex-1 flex flex-col">
      {/* Page Header */}
      <div className="border-b border-gray-200 bg-white px-6 py-4">
        <div className="flex items-center justify-between">
          <div>
            <h1 className="text-xl font-semibold text-gray-900">Prospecting</h1>
            <p className="text-sm text-gray-500 mt-1">
              Track website visitors and identify potential leads
            </p>
          </div>
        </div>

        {/* Tabs */}
        <div className="flex gap-4 mt-4">
          <button
            type="button"
            onClick={() => setActiveTab('visitors')}
            className={`pb-2 text-sm font-medium border-b-2 transition-colors ${
              activeTab === 'visitors'
                ? 'border-indigo-500 text-indigo-600'
                : 'border-transparent text-gray-500 hover:text-gray-700 hover:border-gray-300'
            }`}
          >
            Visitors
          </button>
          <button
            type="button"
            onClick={() => setActiveTab('pixel-setup')}
            className={`pb-2 text-sm font-medium border-b-2 transition-colors ${
              activeTab === 'pixel-setup'
                ? 'border-indigo-500 text-indigo-600'
                : 'border-transparent text-gray-500 hover:text-gray-700 hover:border-gray-300'
            }`}
          >
            Pixel Setup
          </button>
        </div>
      </div>

      {/* Tab Content */}
      <div className="flex-1 p-6">
        {activeTab === 'visitors' && <VisitorsTab workspaceId={workspaceId} />}
        {activeTab === 'pixel-setup' && <PixelSetupTab workspaceId={workspaceId} />}
      </div>
    </div>
  )
}
