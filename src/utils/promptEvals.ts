import type { GatedPrompt, PromptEval, PromptEvalStatus } from '@/types/admin'

const NETWORKS: Record<string, string> = { linkedin: 'LinkedIn', twitter: 'X' }

/** "LinkedIn writer" for agent_writer_linkedin. */
export function promptLabel(name: string): string {
  const network = name.replace(/^agent_writer_/, '')
  return `${NETWORKS[network] ?? network} writer`
}

export const STATUS_LABELS: Record<PromptEvalStatus, string> = {
  running: 'Running',
  passed: 'Passed',
  failed: 'Failed',
  accepted: 'Accepted',
  errored: "Couldn't finish",
}

export function versionLabel(version: number | null): string {
  return version === null ? 'the built-in prompt' : `v${version}`
}

/** One line on a prompt's state: what PostHog has released and what the writers get. */
export function promptState(prompt: GatedPrompt): string {
  if (prompt.released_version === null) return 'No released version in PostHog; the writers use the built-in prompt.'
  if (prompt.released_version === prompt.served_version) return `The writers use ${versionLabel(prompt.served_version)}, the released version.`
  return `PostHog has released v${prompt.released_version}; the writers keep ${versionLabel(prompt.served_version)} until it passes an eval.`
}

/** Whether a person can start an eval of the released version: it isn't in use and has no eval that counts. */
export function canEvaluate(prompt: GatedPrompt, evals: PromptEval[]): boolean {
  if (prompt.released_version === null || prompt.released_version === prompt.served_version) return false
  return !evals.some((e) => e.prompt_name === prompt.name && e.version === prompt.released_version && e.status !== 'errored')
}

const percent = (value: number) => `${Math.round(value * 100)}%`

/** The eval's findings in short lines, for its card. A failed eval's reasons are shown apart, so it gets only the first line. */
export function evalFindings(e: PromptEval): string[] {
  const s = e.summary
  if (e.status === 'running') return [`${e.cases_count} briefs replayed so far.`]
  if (e.status === 'errored') return [e.error ?? 'The eval stopped.']
  const lines: string[] = []
  if (s.cases !== undefined) lines.push(`${s.cases} past briefs replayed with v${e.version} and ${versionLabel(e.baseline_version)}.`)
  if (e.status === 'failed') return lines
  if (s.preference !== undefined && s.preference !== null) lines.push(`Authors would prefer v${e.version}'s post ${percent(s.preference)} of the time.`)
  if (s.candidate?.mean_rank != null && s.baseline?.mean_rank != null) {
    lines.push(`Judge rank ${s.candidate.mean_rank.toFixed(2)} against ${s.baseline.mean_rank.toFixed(2)}.`)
  }
  if (s.candidate && s.baseline) lines.push(`No post: ${s.candidate.failed} briefs against ${s.baseline.failed}.`)
  return lines
}

export function anyRunning(evals: PromptEval[]): boolean {
  return evals.some((e) => e.status === 'running')
}
