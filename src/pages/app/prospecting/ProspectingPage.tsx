import { useState, useCallback } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import {
  Users, Eye, Sparkles, TrendingUp, Copy, Check, Trash2, Code, Plus,
} from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useDebounce } from '@/hooks/useDebounce'
import { usePagination } from '@/hooks/usePagination'
import { pixelApi } from '@/api/pixel'
import type { PixelConfig, VisitorSession, VisitorStats } from '@/types'
import { formatRelative } from '@/lib/utils'
import { PageHeader } from '@/components/shared/PageHeader'
import { EnhancedFeatureGate } from '@/components/shared/FeatureGate'
import { SourceBadge } from './SourceBadge'
import { VisitorDetailDialog } from './VisitorDetailDialog'

import { Card, CardContent } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { Tabs, TabsList, TabsTrigger, TabsContent } from '@/components/ui/tabs'
import {
  Table, TableHeader, TableRow, TableHead, TableBody, TableCell,
} from '@/components/ui/table'
import { Skeleton } from '@/components/ui/skeleton'

// ── Stat Card ──

function StatCard({ title, value, icon: Icon, description }: {
  title: string
  value: string | number
  icon: React.ElementType
  description?: string
}) {
  return (
    <Card>
      <CardContent className="pt-6">
        <div className="flex items-center justify-between">
          <div>
            <p className="text-sm text-muted-foreground">{title}</p>
            <p className="text-2xl font-bold mt-1">{value}</p>
            {description && (
              <p className="text-xs text-muted-foreground mt-1">{description}</p>
            )}
          </div>
          <div className="rounded-lg bg-primary/10 p-3">
            <Icon className="h-5 w-5 text-primary" />
          </div>
        </div>
      </CardContent>
    </Card>
  )
}

// ── Visitors Tab ──

function VisitorsTab({ workspaceId }: { workspaceId: string }) {
  const queryClient = useQueryClient()
  const [enrichedFilter, setEnrichedFilter] = useState('all')
  const [sourceFilter, setSourceFilter] = useState('all')
  const [searchInput, setSearchInput] = useState('')
  const debouncedSearch = useDebounce(searchInput, 300)
  const { page, perPage, nextPage, prevPage, goToPage } = usePagination({ initialPerPage: 25 })
  const [selectedVisitor, setSelectedVisitor] = useState<VisitorSession | null>(null)
  const [detailOpen, setDetailOpen] = useState(false)

  const filters = {
    ...(enrichedFilter !== 'all' ? { enriched: enrichedFilter as 'true' | 'false' } : {}),
    ...(sourceFilter !== 'all' ? { source: sourceFilter } : {}),
    ...(debouncedSearch ? { search: debouncedSearch } : {}),
    page,
    per_page: perPage,
  }

  const visitorsQuery = useQuery({
    queryKey: ['visitors', workspaceId, filters],
    queryFn: () => pixelApi.listVisitors(workspaceId, filters),
    enabled: !!workspaceId,
  })

  const statsQuery = useQuery({
    queryKey: ['visitor-stats', workspaceId],
    queryFn: () => pixelApi.getStats(workspaceId),
    enabled: !!workspaceId,
  })

  const enrichMutation = useMutation({
    mutationFn: (visitorId: string) => pixelApi.enrichVisitor(workspaceId, visitorId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['visitors', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['visitor-stats', workspaceId] })
    },
  })

  const visitors = visitorsQuery.data?.visitors || []
  const meta = visitorsQuery.data?.meta
  const stats: VisitorStats | undefined = statsQuery.data

  const topSource = stats?.by_source
    ? Object.entries(stats.by_source)
        .filter(([key]) => key !== 'direct' && key !== 'other' && key !== '')
        .sort(([, a], [, b]) => b - a)[0]
    : null

  const handleRowClick = (visitor: VisitorSession) => {
    setSelectedVisitor(visitor)
    setDetailOpen(true)
  }

  return (
    <div className="space-y-6">
      {/* Stats Strip */}
      <div className="grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-4">
        {statsQuery.isLoading ? (
          Array.from({ length: 4 }).map((_, i) => (
            <Card key={i}>
              <CardContent className="pt-6">
                <Skeleton className="h-4 w-24 mb-2" />
                <Skeleton className="h-8 w-16" />
              </CardContent>
            </Card>
          ))
        ) : (
          <>
            <StatCard
              title="Total Visitors"
              value={stats?.total_visitors ?? 0}
              icon={Users}
            />
            <StatCard
              title="Social Visitors"
              value={stats?.social_visitors ?? 0}
              icon={TrendingUp}
              description="From LinkedIn, X, Facebook, Instagram"
            />
            <StatCard
              title="Enriched"
              value={stats?.enriched_count ?? 0}
              icon={Sparkles}
            />
            <StatCard
              title="Top Source"
              value={topSource ? topSource[0] : 'N/A'}
              icon={Eye}
              description={topSource ? `${topSource[1]} visitors` : 'No social traffic yet'}
            />
          </>
        )}
      </div>

      {/* Filters */}
      <div className="flex items-center gap-3">
        <Input
          value={searchInput}
          onChange={(e) => setSearchInput(e.target.value)}
          placeholder="Search by email, company, or visitor ID..."
          className="flex-1"
        />
        <Select value={sourceFilter} onValueChange={setSourceFilter}>
          <SelectTrigger className="w-[160px]">
            <SelectValue placeholder="Source" />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="all">All Sources</SelectItem>
            <SelectItem value="linkedin">LinkedIn</SelectItem>
            <SelectItem value="twitter">X / Twitter</SelectItem>
            <SelectItem value="facebook">Facebook</SelectItem>
            <SelectItem value="instagram">Instagram</SelectItem>
            <SelectItem value="google">Google</SelectItem>
            <SelectItem value="direct">Direct</SelectItem>
            <SelectItem value="other">Other</SelectItem>
          </SelectContent>
        </Select>
        <Select value={enrichedFilter} onValueChange={setEnrichedFilter}>
          <SelectTrigger className="w-[150px]">
            <SelectValue placeholder="Status" />
          </SelectTrigger>
          <SelectContent>
            <SelectItem value="all">All Visitors</SelectItem>
            <SelectItem value="true">Enriched</SelectItem>
            <SelectItem value="false">Not Enriched</SelectItem>
          </SelectContent>
        </Select>
      </div>

      {/* Visitors Table */}
      <Card>
        <Table>
          <TableHeader>
            <TableRow>
              <TableHead>Visitor</TableHead>
              <TableHead>Company</TableHead>
              <TableHead>Source</TableHead>
              <TableHead className="text-center">Pages</TableHead>
              <TableHead>Last Seen</TableHead>
              <TableHead className="text-center">Status</TableHead>
              <TableHead className="text-right">Actions</TableHead>
            </TableRow>
          </TableHeader>
          <TableBody>
            {visitorsQuery.isLoading && (
              <TableRow>
                <TableCell colSpan={7} className="py-8 text-center">
                  <div className="flex flex-col items-center gap-2">
                    <Skeleton className="h-4 w-32" />
                    <Skeleton className="h-4 w-24" />
                  </div>
                </TableCell>
              </TableRow>
            )}

            {!visitorsQuery.isLoading && visitors.length === 0 && (
              <TableRow>
                <TableCell colSpan={7} className="py-8 text-center text-muted-foreground">
                  No visitors found matching your filters.
                </TableCell>
              </TableRow>
            )}

            {visitors.map((visitor: VisitorSession) => (
              <TableRow
                key={visitor.id}
                className="cursor-pointer"
                onClick={() => handleRowClick(visitor)}
              >
                <TableCell>
                  <div>
                    <p className="text-sm font-medium truncate max-w-[180px]">
                      {visitor.email || visitor.company || 'Anonymous'}
                    </p>
                    <p className="text-xs text-muted-foreground font-mono truncate max-w-[180px]">
                      {visitor.visitor_id}
                    </p>
                  </div>
                </TableCell>
                <TableCell>
                  <span className="text-sm">{visitor.company || '-'}</span>
                </TableCell>
                <TableCell>
                  <SourceBadge source={visitor.referrer_source} />
                </TableCell>
                <TableCell className="text-center">
                  <Badge variant="secondary">{visitor.page_view_count}</Badge>
                </TableCell>
                <TableCell>
                  <span className="text-sm text-muted-foreground">
                    {formatRelative(visitor.last_seen_at)}
                  </span>
                </TableCell>
                <TableCell className="text-center">
                  {visitor.enriched ? (
                    <Badge variant="outline" className="bg-green-50 text-green-700 border-green-200">
                      Enriched
                    </Badge>
                  ) : (
                    <Badge variant="outline" className="text-muted-foreground">
                      Unknown
                    </Badge>
                  )}
                </TableCell>
                <TableCell className="text-right">
                  <div className="flex items-center justify-end gap-2" onClick={(e) => e.stopPropagation()}>
                    {visitor.linkedin_url && (
                      <Button variant="ghost" size="sm" asChild>
                        <a href={visitor.linkedin_url} target="_blank" rel="noopener noreferrer">
                          LinkedIn
                        </a>
                      </Button>
                    )}
                    {!visitor.enriched && (
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => enrichMutation.mutate(visitor.id)}
                        disabled={enrichMutation.isPending}
                      >
                        <Sparkles className="h-3.5 w-3.5 mr-1" />
                        Enrich
                      </Button>
                    )}
                  </div>
                </TableCell>
              </TableRow>
            ))}
          </TableBody>
        </Table>

        {/* Pagination */}
        {meta && meta.total_pages > 1 && (
          <div className="px-4 py-3 border-t flex items-center justify-between">
            <p className="text-sm text-muted-foreground">
              Page {meta.page} of {meta.total_pages} ({meta.total_count} visitors)
            </p>
            <div className="flex items-center gap-1">
              <Button
                variant="outline"
                size="sm"
                onClick={prevPage}
                disabled={page <= 1}
              >
                Previous
              </Button>
              {Array.from({ length: Math.min(5, meta.total_pages) }, (_, i) => {
                const pageNum = i + 1
                return (
                  <Button
                    key={pageNum}
                    variant={page === pageNum ? 'default' : 'outline'}
                    size="sm"
                    onClick={() => goToPage(pageNum)}
                  >
                    {pageNum}
                  </Button>
                )
              })}
              <Button
                variant="outline"
                size="sm"
                onClick={nextPage}
                disabled={page >= meta.total_pages}
              >
                Next
              </Button>
            </div>
          </div>
        )}
      </Card>

      {/* Visitor Detail Dialog */}
      <VisitorDetailDialog
        workspaceId={workspaceId}
        visitor={selectedVisitor}
        open={detailOpen}
        onOpenChange={setDetailOpen}
      />
    </div>
  )
}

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
      {/* Add Pixel */}
      <Card>
        <CardContent className="pt-6">
          <h3 className="text-base font-semibold mb-2">Add Tracking Pixel</h3>
          <p className="text-sm text-muted-foreground mb-4">
            Enter the domain where you want to track visitor activity. The pixel will record
            page views and help identify potential leads visiting your website.
          </p>
          <div className="flex gap-3">
            <Input
              value={newDomain}
              onChange={(e) => setNewDomain(e.target.value)}
              placeholder="example.com"
              className="flex-1"
              onKeyDown={(e) => {
                if (e.key === 'Enter') handleCreate()
              }}
            />
            <Button
              onClick={handleCreate}
              disabled={!newDomain.trim() || createMutation.isPending}
            >
              <Plus className="h-4 w-4 mr-2" />
              {createMutation.isPending ? 'Creating...' : 'Add Pixel'}
            </Button>
          </div>
          {createMutation.error && (
            <p className="mt-2 text-sm text-destructive">
              {(createMutation.error as Error).message || 'Failed to create pixel config'}
            </p>
          )}
        </CardContent>
      </Card>

      {/* Existing Pixels */}
      {configs.length > 0 && (
        <Card>
          <CardContent className="pt-6">
            <h3 className="text-base font-semibold mb-4">Your Pixels</h3>
            <div className="divide-y">
              {configs.map((config: PixelConfig) => (
                <div key={config.id} className="py-4 first:pt-0 last:pb-0">
                  <div className="flex items-center justify-between">
                    <div className="flex items-center gap-3">
                      <div
                        className={`w-2 h-2 rounded-full ${
                          config.is_active ? 'bg-green-500' : 'bg-gray-400'
                        }`}
                      />
                      <div>
                        <p className="text-sm font-medium">{config.domain}</p>
                        <p className="text-xs text-muted-foreground font-mono">{config.pixel_id}</p>
                      </div>
                    </div>
                    <div className="flex items-center gap-2">
                      <Button
                        variant="outline"
                        size="sm"
                        onClick={() =>
                          setSelectedConfigId(
                            selectedConfigId === config.id ? null : config.id
                          )
                        }
                      >
                        <Code className="h-3.5 w-3.5 mr-1.5" />
                        {selectedConfigId === config.id ? 'Hide Snippet' : 'Get Snippet'}
                      </Button>
                      <Button
                        variant="ghost"
                        size="sm"
                        className="text-destructive hover:text-destructive"
                        onClick={() => {
                          if (window.confirm('Are you sure you want to delete this pixel?')) {
                            deleteMutation.mutate(config.id)
                          }
                        }}
                        disabled={deleteMutation.isPending}
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </Button>
                    </div>
                  </div>

                  {/* Snippet Display */}
                  {selectedConfigId === config.id && snippetQuery.data && (
                    <div className="mt-4 space-y-3">
                      <div className="relative">
                        <pre className="bg-gray-950 text-green-400 text-xs rounded-lg p-4 overflow-x-auto whitespace-pre-wrap">
                          {snippetQuery.data.snippet}
                        </pre>
                        <Button
                          variant="secondary"
                          size="sm"
                          className="absolute top-2 right-2"
                          onClick={handleCopySnippet}
                        >
                          {copiedSnippet ? (
                            <><Check className="h-3.5 w-3.5 mr-1" /> Copied!</>
                          ) : (
                            <><Copy className="h-3.5 w-3.5 mr-1" /> Copy</>
                          )}
                        </Button>
                      </div>

                      <Card className="bg-blue-50 border-blue-200">
                        <CardContent className="pt-4 pb-4">
                          <h4 className="text-sm font-medium text-blue-900 mb-2">Setup Instructions</h4>
                          <ol className="text-sm text-blue-800 space-y-1.5 list-decimal list-inside">
                            <li>Copy the tracking snippet above</li>
                            <li>
                              Paste it into the <code className="bg-blue-100 px-1 rounded text-xs">&lt;head&gt;</code> section of every page on{' '}
                              <strong>{config.domain}</strong>
                            </li>
                            <li>The pixel will automatically track page views from visitors</li>
                            <li>
                              To identify visitors, call{' '}
                              <code className="bg-blue-100 px-1 rounded text-xs">
                                {"olli('identify', { email: '...', company: '...' })"}
                              </code>
                            </li>
                            <li>View tracked visitors in the Visitors tab</li>
                          </ol>
                        </CardContent>
                      </Card>

                      {/* Vector Bridge Instructions */}
                      <Card className="bg-purple-50 border-purple-200">
                        <CardContent className="pt-4 pb-4">
                          <h4 className="text-sm font-medium text-purple-900 mb-2">
                            Vector Integration (Optional)
                          </h4>
                          <p className="text-sm text-purple-800 mb-2">
                            Bridge Vector visitor identifications to enrich your visitor data automatically:
                          </p>
                          <pre className="bg-purple-100 text-purple-900 text-xs rounded p-3 overflow-x-auto whitespace-pre-wrap">{`// Bridge Vector identifications to Olli
if (window.vector) {
  window.vector.on('identify', function(data) {
    olli('identify', {
      email: data.email,
      company: data.company,
      linkedin_url: data.linkedin_url
    });
  });
}`}</pre>
                        </CardContent>
                      </Card>
                    </div>
                  )}
                  {selectedConfigId === config.id && snippetQuery.isLoading && (
                    <div className="mt-4">
                      <Skeleton className="h-32 w-full" />
                    </div>
                  )}
                </div>
              ))}
            </div>
          </CardContent>
        </Card>
      )}

      {/* Empty State */}
      {configs.length === 0 && !configsQuery.isLoading && (
        <Card>
          <CardContent className="pt-6">
            <div className="text-center py-8">
              <Code className="mx-auto h-12 w-12 text-muted-foreground" />
              <h3 className="mt-3 text-sm font-semibold">No tracking pixels</h3>
              <p className="mt-1 text-sm text-muted-foreground">
                Add a tracking pixel to start monitoring website visitors.
              </p>
            </div>
          </CardContent>
        </Card>
      )}
    </div>
  )
}

// ── Main Page ──

export default function ProspectingPage() {
  const { workspaceId } = useWorkspace()

  return (
    <div className="flex-1 flex flex-col">
      <div className="px-6 pt-6">
        <PageHeader
          title="Prospecting"
          description="Track website visitors and identify potential leads from social selling activity"
        />
      </div>

      <EnhancedFeatureGate
        feature="pixel_tracking"
        upgradeMessage="Upgrade to Team or Custom to track website visitors and identify leads"
      >
        <div className="flex-1 px-6 pb-6">
          <Tabs defaultValue="visitors">
            <TabsList>
              <TabsTrigger value="visitors">
                <Users className="h-4 w-4 mr-2" />
                Visitors
              </TabsTrigger>
              <TabsTrigger value="pixel-setup">
                <Code className="h-4 w-4 mr-2" />
                Pixel Setup
              </TabsTrigger>
            </TabsList>

            <TabsContent value="visitors" className="mt-6">
              <VisitorsTab workspaceId={workspaceId} />
            </TabsContent>

            <TabsContent value="pixel-setup" className="mt-6">
              <PixelSetupTab workspaceId={workspaceId} />
            </TabsContent>
          </Tabs>
        </div>
      </EnhancedFeatureGate>
    </div>
  )
}
