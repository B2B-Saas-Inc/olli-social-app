import type { AgentRun, AgentRunOutput } from '@/api/agentRuns'

const NETWORKS: Record<string, string> = {
  linkedin: 'LinkedIn', twitter: 'X', facebook: 'Facebook', instagram: 'Instagram', threads: 'Threads', bluesky: 'Bluesky',
}

const plural = (count: number, word: string) => `${count} ${word}${count === 1 ? '' : 's'}`

/** What a past run left, in a few words: for the Agents tab's list of runs. */
export function agentRunSummary(run: Pick<AgentRun, 'status' | 'output'>): string {
  if (run.status === 'queued') return 'Waiting to start'
  if (run.status === 'running') return 'Writing'
  if (run.status === 'halted') return 'Stopped'
  if (run.status === 'failed') return "Didn't finish"
  const output = run.output as Partial<AgentRunOutput>
  const drafts = output.drafts?.length ?? 0
  const asks = output.needs_detail?.length ?? 0
  const parts = [drafts > 0 || asks === 0 ? plural(drafts, 'draft') : null, asks > 0 ? plural(asks, 'question') : null]
  return parts.filter(Boolean).join(', ')
}

/** The networks a run was asked to write for, by name. */
export function agentRunNetworks(run: Pick<AgentRun, 'input'>): string {
  return (run.input.platforms ?? []).map((platform) => NETWORKS[platform] ?? platform).join(', ')
}
