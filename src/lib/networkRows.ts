import type { MetricsCoverage, NetworkStats } from '@/types/analytics'
import { networkName } from './social.ts'

export interface NetworkRow {
  platform: string
  stats: NetworkStats | undefined
  coverage: MetricsCoverage | undefined
  /** No posts on this network in the period, so there is nothing to read. */
  empty: boolean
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
    const unavailable = new Set([...(coverageFor.get(platform)?.unavailable ?? []), ...(stats?.unread ?? [])])
    return {
      platform,
      stats,
      coverage: coverageFor.get(platform),
      empty: !stats || stats.posts === 0,
      noReach: unavailable.has('impressions') && unavailable.has('views'),
      unread: !!stats && stats.posts > 0 && stats.posts_with_numbers === 0,
      unavailable,
    }
  })
}

/**
 * The reach of each network with posts, for the page's state sentence. A
 * network with no posts in the period has nothing to read, so it is left out.
 */
export function reachReadings(rows: NetworkRow[]): { name: string; impressions: number | null }[] {
  return rows.filter((row) => !row.empty).map((row) => ({
    name: networkName(row.platform),
    impressions: row.noReach || row.unread || (row.coverage?.status === 'needs_permission' && !row.stats?.posts_with_numbers)
      ? null
      : row.stats?.impressions ?? 0,
  }))
}
