import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { automationsApi } from '@/api/automations'
import { cn } from '@/lib/utils'
import { runOutcome, runProgress } from '@/utils/automations'

/** Recent runs, newest first, each with what it produced or why it stopped (spec 7.2). */
export function RecentRuns({ workspaceId, automationId, timeZone }: { workspaceId: string; automationId: string; timeZone?: string }) {
  const runs = useQuery({
    queryKey: ['automation-runs', workspaceId, automationId],
    queryFn: () => automationsApi.runs(workspaceId, automationId),
    enabled: !!workspaceId,
    // A test or a run in progress finishes in the background.
    refetchInterval: (query) => (query.state.data?.runs.some((r) => r.status === 'running') ? 3000 : false),
  })
  const list = runs.data?.runs ?? []

  return (
    <section aria-labelledby="recent-runs">
      <h2 id="recent-runs" className="border-b border-border-default pb-3 text-lg font-semibold text-text-primary">Recent runs</h2>
      {runs.isLoading ? (
        <p className="py-4 text-sm text-text-secondary">Loading…</p>
      ) : list.length === 0 ? (
        <p className="py-4 text-sm text-text-secondary">No runs yet. Test it to see what it would make.</p>
      ) : (
        <ol className="divide-y divide-border-default border-b border-border-default">
          {list.map((run) => (
            <li key={run.id} className="space-y-0.5 py-4">
              <p className="font-semibold text-text-primary">{run.title || 'Untitled item'}</p>
              <p className="text-sm text-text-secondary">{runProgress(run, timeZone)}</p>
              <p className={cn('text-sm', run.status === 'failed' ? 'text-status-negative-text' : 'text-text-primary')}>
                {runOutcome(run, timeZone)}
                {(run.status === 'held' || run.status === 'drafted') && run.draft_id && (
                  <> <Link to="/drafts" className="text-text-link underline-offset-4 hover:underline">Open Drafts</Link></>
                )}
              </p>
            </li>
          ))}
        </ol>
      )}
    </section>
  )
}
