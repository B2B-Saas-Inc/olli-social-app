import { Fragment } from 'react'
import toast from 'react-hot-toast'
import { RefreshCwIcon } from '@olli-social/icons/react'
import { useSyncXMetrics } from '@/hooks/useAnalytics'
import { networkName } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'
import type { MetricsCoverage, NetworkStats } from '@/types/analytics'
import { networkRows, type NetworkRow } from '@/lib/networkRows'
import { sortRows, type SortValue } from '@/lib/sortRows'
import { SortableHeader, useSort } from '@/components/shared/SortableHeader'
import { NetworkLogo } from '@/components/social/NetworkLogo'
import { Button } from '@/components/ui/button'
import { formatDate, formatNumber } from '@/lib/utils'

export { networkName }
export { networkRows, reachReadings } from '@/lib/networkRows'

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

type Column = 'network' | 'posts' | 'impressions' | 'likes' | 'comments' | 'shares' | 'rate' | 'read'

const rateOf = (row: NetworkRow) =>
  row.stats && !row.noReach && !row.unread && row.stats.impressions > 0 ? (row.stats.engagement / row.stats.impressions) * 100 : null

function valueOf(row: NetworkRow, column: Column): SortValue {
  if (column === 'network') return networkName(row.platform)
  if (row.empty || !row.stats) return null
  if (column === 'posts') return row.stats.posts
  if (column === 'read') return row.stats.synced_at
  if (column === 'rate') return rateOf(row)
  if (row.unread || (column === 'impressions' ? row.noReach : row.unavailable.has(column))) return null
  return row.stats[column]
}

export function NetworkBreakdown({ networks, coverage }: { networks: NetworkStats[]; coverage: MetricsCoverage[] }) {
  const { sort, onSort } = useSort<Column>('impressions')
  const rows = sortRows(networkRows(networks, coverage), (row) => valueOf(row, sort.key), sort.direction)
  const header = { sort, onSort }

  if (rows.length === 0) {
    return (
      <p className="text-text-secondary">
        No published posts in this period. Connect a network in Settings and publish through Olli to see its numbers here.
      </p>
    )
  }

  const top = Math.max(1, ...rows.map((row) => (row.empty || row.noReach || row.unread ? 0 : row.stats?.impressions ?? 0)))

  return (
    <div className="overflow-x-auto">
      <table className="w-full min-w-[820px] text-sm">
        <caption className="sr-only">Readings by network. Choose a column header to sort.</caption>
        <thead>
          <tr className="border-b border-border-brand-subtle text-left text-text-secondary">
            <SortableHeader column="network" className="pr-4" {...header}>Network</SortableHeader>
            <SortableHeader column="posts" numeric className="pr-6" {...header}>Posts</SortableHeader>
            <SortableHeader column="impressions" numeric className="text-left" {...header}>Impressions and views</SortableHeader>
            <SortableHeader column="likes" numeric className="pl-4" {...header}>Likes</SortableHeader>
            <SortableHeader column="comments" numeric className="pl-4" {...header}>Comments</SortableHeader>
            <SortableHeader column="shares" numeric className="pl-4" {...header}>Shares</SortableHeader>
            <SortableHeader column="rate" numeric className="pl-4" {...header}>Engagement rate</SortableHeader>
            <SortableHeader column="read" numeric className="pl-4" {...header}>Last read</SortableHeader>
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
                  <th scope="row" className="py-3 pr-4 text-left font-medium text-text-primary"><span className="flex items-center gap-2.5"><NetworkLogo platform={row.platform} />{networkName(row.platform)}</span></th>
                  <td className="py-3 pr-6 text-right tabular-nums">
                    {formatNumber(stats?.posts ?? 0)}
                    {stats && stats.posts_with_numbers < stats.posts && (
                      <span className="text-text-secondary"> ({inRead(stats.posts_with_numbers)})</span>
                    )}
                  </td>
                  {row.empty ? (
                    <td colSpan={6} className="py-3 pl-4 text-text-secondary">No posts in this period</td>
                  ) : (
                    <>
                      <td className="py-3 pr-4">
                        {reachMissing ? NO_READING : (
                          <span className="flex items-center gap-3">
                            <span className="h-2 w-[180px] shrink-0 rounded-sm bg-surface-muted" aria-hidden>
                              <span className="block h-full rounded-sm bg-fill-brand" style={{ width: `${Math.max(impressions > 0 ? 4 : 0, Math.round((impressions / top) * 100))}%` }} />
                            </span>
                            <span className="font-semibold tabular-nums text-text-primary">{formatNumber(impressions)}</span>
                          </span>
                        )}
                      </td>
                      <td className="py-3 pl-4 text-right tabular-nums"><Figure value={stats?.likes ?? 0} missing={missing('likes')} /></td>
                      <td className="py-3 pl-4 text-right tabular-nums"><Figure value={stats?.comments ?? 0} missing={missing('comments')} /></td>
                      <td className="py-3 pl-4 text-right tabular-nums"><Figure value={stats?.shares ?? 0} missing={missing('shares')} /></td>
                      <td className="py-3 pl-4 text-right tabular-nums">{rateOf(row) == null ? NO_READING : `${rateOf(row)!.toFixed(2)}%`}</td>
                      <td className="whitespace-nowrap py-3 pl-4 text-right text-text-secondary">
                        {stats?.synced_at ? <span className="text-text-primary">{formatDate(stats.synced_at)}</span> : failed ? 'Failed' : 'Not yet'}
                      </td>
                    </>
                  )}
                </tr>
                {note && (
                  <tr className="border-b border-border-subtle">
                    <td colSpan={8} className="pb-3 pl-[26px] text-text-secondary">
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
