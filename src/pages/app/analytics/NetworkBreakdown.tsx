import toast from 'react-hot-toast'
import { RefreshCw } from 'lucide-react'
import { useSyncXMetrics } from '@/hooks/useAnalytics'
import { PLATFORM_NAMES } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'
import type { MetricsCoverage, NetworkStats } from '@/types/analytics'
import type { SocialPlatform } from '@/types'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { formatDate, formatNumber } from '@/lib/utils'

export function networkName(platform: string): string {
  return PLATFORM_NAMES[platform as SocialPlatform] ?? platform
}

/** A dash, not zero, for a number the network does not report here. */
function Figure({ value, unavailable }: { value: number; unavailable: boolean }) {
  return <>{unavailable ? '—' : formatNumber(value)}</>
}

function XSyncButton({ coverage }: { coverage: MetricsCoverage }) {
  const sync = useSyncXMetrics()
  const waitUntil = coverage.next_sync_at ? new Date(coverage.next_sync_at) : null
  const waiting = !!waitUntil && waitUntil > new Date()

  if (coverage.status === 'not_on_plan') return null

  return (
    <Button
      size="sm"
      variant="outline"
      disabled={waiting || sync.isPending}
      onClick={() =>
        sync.mutate(undefined, {
          onSuccess: () => toast.success('Syncing X numbers. They appear in a minute or two.'),
          onError: (error) => toast.error(apiErrorMessage(error, 'Could not sync X numbers.')),
        })
      }
    >
      <RefreshCw className="h-3.5 w-3.5 mr-1.5" />
      {waiting ? `Next sync ${formatDate(coverage.next_sync_at)}` : 'Sync X now'}
    </Button>
  )
}

export function NetworkBreakdown({ networks, coverage }: { networks: NetworkStats[]; coverage: MetricsCoverage[] }) {
  const coverageFor = new Map(coverage.map((entry) => [entry.platform, entry]))
  const platforms = [...new Set([...networks.map((n) => n.platform), ...coverage.map((c) => c.platform)])]

  if (platforms.length === 0) {
    return (
      <Card>
        <CardContent className="p-8 text-center text-sm text-muted-foreground">
          No published posts in this period. Connect a network in Settings and publish through Olli to see its numbers here.
        </CardContent>
      </Card>
    )
  }

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">By network</CardTitle>
      </CardHeader>
      <CardContent className="space-y-4">
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b text-left">
                <th className="pb-2 font-medium text-muted-foreground">Network</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Posts</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Impressions / views</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Likes</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Comments</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Shares</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Last read</th>
              </tr>
            </thead>
            <tbody>
              {platforms.map((platform) => {
                const stats = networks.find((n) => n.platform === platform)
                const unavailable = new Set(coverageFor.get(platform)?.unavailable ?? [])
                const noReach = unavailable.has('impressions') && unavailable.has('views')
                const failed = coverageFor.get(platform)?.status === 'failed'
                return (
                  <tr key={platform} className="border-b last:border-0">
                    <td className="py-3 font-medium">{networkName(platform)}</td>
                    <td className="py-3 text-right">
                      {formatNumber(stats?.posts ?? 0)}
                      {stats && stats.posts_with_numbers < stats.posts && (
                        <span className="text-xs text-muted-foreground"> ({stats.posts_with_numbers} read)</span>
                      )}
                    </td>
                    <td className="py-3 text-right"><Figure value={stats?.impressions ?? 0} unavailable={noReach} /></td>
                    <td className="py-3 text-right"><Figure value={stats?.likes ?? 0} unavailable={unavailable.has('likes')} /></td>
                    <td className="py-3 text-right"><Figure value={stats?.comments ?? 0} unavailable={unavailable.has('comments')} /></td>
                    <td className="py-3 text-right"><Figure value={stats?.shares ?? 0} unavailable={unavailable.has('shares')} /></td>
                    <td className="py-3 text-right text-muted-foreground whitespace-nowrap">
                      {stats?.synced_at ? formatDate(stats.synced_at) : failed ? 'Failed' : 'Not yet'}
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>

        {coverage.filter((entry) => entry.message).map((entry) => (
          <div key={entry.platform} className="flex flex-wrap items-center justify-between gap-3 rounded-md border p-3 text-sm">
            <div className="flex items-center gap-2">
              <Badge variant="secondary" className="text-xs">{networkName(entry.platform)}</Badge>
              <span className="text-muted-foreground">{entry.message}</span>
            </div>
            {entry.platform === 'twitter' && <XSyncButton coverage={entry} />}
          </div>
        ))}
      </CardContent>
    </Card>
  )
}
