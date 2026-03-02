import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import {
  Mail, Building2, Briefcase, ExternalLink, Eye, Clock,
  Sparkles, Globe, Loader2,
} from 'lucide-react'
import { pixelApi } from '@/api/pixel'
import type { VisitorSession, PageViewRecord } from '@/types'
import { formatRelative, formatDateTime } from '@/lib/utils'
import { SourceBadge } from './SourceBadge'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle,
} from '@/components/ui/dialog'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Separator } from '@/components/ui/separator'

interface VisitorDetailDialogProps {
  workspaceId: string
  visitor: VisitorSession | null
  open: boolean
  onOpenChange: (open: boolean) => void
}

export function VisitorDetailDialog({
  workspaceId,
  visitor,
  open,
  onOpenChange,
}: VisitorDetailDialogProps) {
  const queryClient = useQueryClient()

  const detailQuery = useQuery({
    queryKey: ['visitor-detail', workspaceId, visitor?.id],
    queryFn: () => pixelApi.getVisitor(workspaceId, visitor!.id),
    enabled: open && !!visitor?.id,
  })

  const enrichMutation = useMutation({
    mutationFn: () => pixelApi.enrichVisitor(workspaceId, visitor!.id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['visitor-detail', workspaceId, visitor?.id] })
      queryClient.invalidateQueries({ queryKey: ['visitors', workspaceId] })
    },
  })

  const detail = detailQuery.data
  const pageViews = detail?.recent_page_views || []
  const displayName = detail?.email || detail?.company || 'Anonymous Visitor'

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-2xl max-h-[85vh] overflow-hidden flex flex-col">
        <DialogHeader>
          <DialogTitle className="text-lg">{displayName}</DialogTitle>
        </DialogHeader>

        {detailQuery.isLoading ? (
          <div className="flex items-center justify-center py-12">
            <Loader2 className="h-6 w-6 animate-spin text-muted-foreground" />
          </div>
        ) : detail ? (
          <div className="flex gap-6 overflow-hidden flex-1 min-h-0">
            {/* Left: Profile */}
            <div className="w-1/2 space-y-4 overflow-y-auto pr-2">
              {detail.company && (
                <InfoRow icon={Building2} label="Company" value={detail.company} />
              )}
              {detail.job_title && (
                <InfoRow icon={Briefcase} label="Job Title" value={detail.job_title} />
              )}
              {detail.email && (
                <InfoRow icon={Mail} label="Email" value={detail.email} />
              )}
              {detail.linkedin_url && (
                <div className="flex items-start gap-3">
                  <ExternalLink className="h-4 w-4 mt-0.5 text-muted-foreground shrink-0" />
                  <div>
                    <p className="text-xs text-muted-foreground">LinkedIn</p>
                    <a
                      href={detail.linkedin_url}
                      target="_blank"
                      rel="noopener noreferrer"
                      className="text-sm text-blue-600 hover:underline truncate block max-w-[200px]"
                    >
                      View Profile
                    </a>
                  </div>
                </div>
              )}

              <Separator />

              <div className="flex items-center gap-2">
                <SourceBadge source={detail.referrer_source} />
                {detail.enriched ? (
                  <Badge variant="outline" className="bg-green-50 text-green-700 border-green-200">
                    <Sparkles className="h-3 w-3 mr-1" />
                    Enriched
                    {detail.enrichment_provider && ` (${detail.enrichment_provider})`}
                  </Badge>
                ) : (
                  <Badge variant="outline" className="text-muted-foreground">
                    Not Enriched
                  </Badge>
                )}
              </div>

              <div className="grid grid-cols-3 gap-3">
                <StatBlock
                  icon={Clock}
                  label="First Seen"
                  value={formatRelative(detail.first_seen_at)}
                />
                <StatBlock
                  icon={Clock}
                  label="Last Seen"
                  value={formatRelative(detail.last_seen_at)}
                />
                <StatBlock
                  icon={Eye}
                  label="Page Views"
                  value={String(detail.page_view_count)}
                />
              </div>

              {!detail.enriched && (
                <Button
                  variant="outline"
                  size="sm"
                  className="w-full"
                  onClick={() => enrichMutation.mutate()}
                  disabled={enrichMutation.isPending}
                >
                  {enrichMutation.isPending ? (
                    <Loader2 className="h-4 w-4 mr-2 animate-spin" />
                  ) : (
                    <Sparkles className="h-4 w-4 mr-2" />
                  )}
                  Enrich Visitor
                </Button>
              )}
            </div>

            {/* Right: Activity Timeline */}
            <div className="w-1/2 flex flex-col overflow-hidden">
              <h4 className="text-sm font-medium text-muted-foreground mb-3">
                Recent Activity ({pageViews.length})
              </h4>
              <div className="flex-1 overflow-y-auto space-y-2 pr-1">
                {pageViews.length === 0 ? (
                  <p className="text-sm text-muted-foreground text-center py-4">
                    No page views recorded yet.
                  </p>
                ) : (
                  pageViews.map((pv: PageViewRecord, i: number) => (
                    <PageViewItem key={i} pageView={pv} />
                  ))
                )}
              </div>
            </div>
          </div>
        ) : null}
      </DialogContent>
    </Dialog>
  )
}

function InfoRow({ icon: Icon, label, value }: {
  icon: React.ElementType
  label: string
  value: string
}) {
  return (
    <div className="flex items-start gap-3">
      <Icon className="h-4 w-4 mt-0.5 text-muted-foreground shrink-0" />
      <div className="min-w-0">
        <p className="text-xs text-muted-foreground">{label}</p>
        <p className="text-sm font-medium truncate">{value}</p>
      </div>
    </div>
  )
}

function StatBlock({ icon: Icon, label, value }: {
  icon: React.ElementType
  label: string
  value: string
}) {
  return (
    <div className="rounded-lg border p-2 text-center">
      <Icon className="h-3.5 w-3.5 mx-auto text-muted-foreground mb-1" />
      <p className="text-xs text-muted-foreground">{label}</p>
      <p className="text-sm font-medium">{value}</p>
    </div>
  )
}

function PageViewItem({ pageView }: { pageView: PageViewRecord }) {
  const urlPath = (() => {
    try {
      return new URL(pageView.url).pathname
    } catch {
      return pageView.url
    }
  })()

  return (
    <div className="flex items-start gap-2 rounded-md border px-3 py-2">
      <Globe className="h-3.5 w-3.5 mt-0.5 text-muted-foreground shrink-0" />
      <div className="min-w-0 flex-1">
        <p className="text-sm truncate" title={pageView.url}>
          {urlPath}
        </p>
        <div className="flex items-center gap-2 mt-0.5">
          {pageView.referrer_source && (
            <SourceBadge source={pageView.referrer_source} className="h-5 text-[10px]" />
          )}
          <span className="text-[11px] text-muted-foreground">
            {formatRelative(pageView.visited_at)}
          </span>
        </div>
      </div>
    </div>
  )
}
