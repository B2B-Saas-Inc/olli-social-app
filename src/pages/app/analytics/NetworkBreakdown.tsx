import { Fragment } from 'react'
import toast from 'react-hot-toast'
import { RefreshCwIcon } from '@olli-social/icons/react'
import { useSyncXMetrics } from '@/hooks/useAnalytics'
import { networkName } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'
import type { MetricsCoverage, NetworkStats } from '@/types/analytics'
import { Button } from '@/components/ui/button'
import { formatDate, formatNumber } from '@/lib/utils'

export { networkName }

export interface NetworkRow {
  platform: string
  stats: NetworkStats | undefined
  coverage: MetricsCoverage | undefined
  /** The network reports neither impressions nor views here. */
  noReach: boolean
  /** It has posts, but none has been read yet. */
  unread: boolean
  unavailable: Set<string>
}

/** One row per network that has posts or a connection. */
export function networkRows(networks: NetworkStats[], coverage: MetricsCoverage[]): NetworkRow[] {
  const coverageFor = new Map(coverage.map((entry) => [entry.platform, entry]))
  const platforms = [...new Set([...networks.map((n) => n.platform), ...coverage.map((c) => c.platform)])]
  return platforms.map((platform) => {
    const stats = networks.find((n) => n.platform === platform)
    const unavailable = new Set(coverageFor.get(platform)?.unavailable ?? [])
    return {
      platform,
      stats,
      coverage: coverageFor.get(platform),
      noReach: unavailable.has('impressions') && unavailable.has('views'),
      unread: !!stats && stats.posts > 0 && stats.posts_with_numbers === 0,
      unavailable,
    }
  })
}

/** The networks whose reach has no reading, for the page's state sentence. */
export function reachReadings(rows: NetworkRow[]): { name: string; impressions: number | null }[] {
  return rows.map((row) => ({
    name: networkName(row.platform),
    impressions: row.noReach || row.unread || (row.coverage?.status === 'needs_permission' && !row.stats?.posts_with_numbers)
      ? null
      : row.stats?.impressions ?? 0,
  }))
}

const NO_READING = <span className="text-text-secondary">No reading</span>

function Figure({ value, missing }: { value: number; missing: boolean }) {
  return missing ? NO_READING : <>{formatNumber(value)}</>
}

function XSyncButton({ coverage }: { coverage: MetricsCoverage }) {
  const sync = useSyncXMetrics()
  const waitUntil = coverage.next_sync_at ? new Date(coverage.next_sync_at) : null
  const waiting = !!waitUntil && waitUntil > new Date()

  if (coverage.status === 'not_on_plan' || waiting) return null

  return (
    <Button
      size="sm"
      variant="ghost"
      className="h-auto px-1 py-0.5 text-text-link"
      disabled={sync.isPending}
      onClick={() =>
        sync.mutate(undefined, {
          onSuccess: () => toast.success('Syncing X numbers. They appear in a minute or two.'),
          onError: (error) => toast.error(apiErrorMessage(error, 'Could not sync X numbers.')),
        })
      }
    >
      <RefreshCwIcon className="mr-1.5 h-3.5 w-3.5" aria-hidden />
      Sync now
    </Button>
  )
}

/** Values in a code-like token (a permission name) are set in mono. */
function Note({ text }: { text: string }) {
  const parts = text.split(/(\b[a-z]+(?:_[a-z]+)+\b)/g)
  return <>{parts.map((part, i) => (i % 2 ? <code key={i} className="font-mono text-xs">{part}</code> : part))}</>
}

export function NetworkBreakdown({ networks, coverage }: { networks: NetworkStats[]; coverage: MetricsCoverage[] }) {
  const rows = networkRows(networks, coverage)

  if (rows.length === 0) {
    return (
      <p className="text-text-secondary">
        No published posts in this period. Connect a network in Settings and publish through Olli to see its numbers here.
      </p>
    )
  }

  const top = Math.max(1, ...rows.map((row) => (row.noReach || row.unread ? 0 : row.stats?.impressions ?? 0)))

  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[600px] text-sm">
        <caption className="sr-only">Readings by network</caption>
        <thead>
          <tr className="border-b border-border-default text-left text-text-secondary">
            <th scope="col" className="py-2 pr-4 font-medium">Network</th>
            <th scope="col" className="py-2 pr-6 text-right font-medium">Posts</th>
            <th scope="col" className="py-2 pr-4 font-medium">Impressions and views</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Likes</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Comments</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Shares</th>
            <th scope="col" className="py-2 pl-4 text-right font-medium">Last read</th>
          </tr>
        </thead>
        <tbody>
          {rows.map((row) => {
            const { stats, unavailable } = row
            const missing = (metric: string) => row.unread || unavailable.has(metric)
            const reachMissing = row.noReach || row.unread
            const impressions = stats?.impressions ?? 0
            const note = row.coverage?.message
            const failed = row.coverage?.status === 'failed'
            return (
              <Fragment key={row.platform}>
                <tr className={note ? '' : 'border-b border-border-subtle'}>
                  <th scope="row" className="py-3 pr-4 text-left font-semibold text-text-primary">{networkName(row.platform)}</th>
                  <td className="py-3 pr-6 text-right tabular-nums">
                    {formatNumber(stats?.posts ?? 0)}
                    {stats && stats.posts_with_numbers < stats.posts && (
                      <span className="text-text-secondary"> ({inRead(stats.posts_with_numbers)})</span>
                    )}
                  </td>
                  <td className="py-3 pr-4">
                    {reachMissing ? NO_READING : (
                      <span className="flex items-center gap-3">
                        <span className="h-2.5 w-[160px] max-w-[30vw]" aria-hidden>
                          <span className="block h-full rounded-sm bg-fill-brand" style={{ width: `${Math.max(impressions > 0 ? 4 : 0, Math.round((impressions / top) * 100))}%` }} />
                        </span>
                        <span className="font-semibold tabular-nums text-text-primary">{formatNumber(impressions)}</span>
                      </span>
                    )}
                  </td>
                  <td className="py-3 pl-4 text-right tabular-nums"><Figure value={stats?.likes ?? 0} missing={missing('likes')} /></td>
                  <td className="py-3 pl-4 text-right tabular-nums"><Figure value={stats?.comments ?? 0} missing={missing('comments')} /></td>
                  <td className="py-3 pl-4 text-right tabular-nums"><Figure value={stats?.shares ?? 0} missing={missing('shares')} /></td>
                  <td className="whitespace-nowrap py-3 pl-4 text-right text-text-secondary">
                    {stats?.synced_at ? <span className="text-text-primary">{formatDate(stats.synced_at)}</span> : failed ? 'Failed' : 'Not yet'}
                  </td>
                </tr>
                {note && (
                  <tr className="border-b border-border-subtle">
                    <td colSpan={7} className="pb-3 text-text-secondary">
                      <span className="inline-flex flex-wrap items-center gap-x-2">
                        <span><Note text={note} /></span>
                        {row.platform === 'twitter' && row.coverage && <XSyncButton coverage={row.coverage} />}
                      </span>
                    </td>
                  </tr>
                )}
              </Fragment>
            )
          })}
        </tbody>
      </table>
    </div>
  )
}

const inRead = (n: number) => `${formatNumber(n)} read`
