// Wording for the Automations page (spec 7.1, 7.2). The server sends each saved
// automation's sentence; sentenceFor mirrors Automation#summary so the form's
// sentence follows unsaved edits.

export type TriggerType = 'rss_item' | 'webhook'
export type PromptMode = 'rotate' | 'first'
export type ScheduleMode = 'next_open_slot' | 'next_weekday_9am' | 'immediately'
/** Who writes the post: the campaign's prompts, or Olli's writer agents. */
export type Writer = 'campaign' | 'agents'
export type RunStatus = 'running' | 'scheduled' | 'held' | 'drafted' | 'failed'

export const NETWORK_NAMES: Record<string, string> = {
  linkedin: 'LinkedIn', twitter: 'X', facebook: 'Facebook', instagram: 'Instagram',
  threads: 'Threads', bluesky: 'Bluesky', youtube: 'YouTube',
}

export const STEP_NAMES: Record<number, string> = {
  1: 'When', 2: 'Make an image', 3: 'Write the post', 4: 'Attach the image', 5: 'Schedule it',
}

const WORDS = ['No', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten']
const LOWER = ['no', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten']
const counted = (n: number) => (n <= 10 ? WORDS[n] : n.toLocaleString('en-US'))
const countedLower = (n: number) => (n <= 10 ? LOWER[n] : n.toLocaleString('en-US'))

/** "LinkedIn and X", "LinkedIn, X and Facebook". */
export function joinWords(words: string[]): string {
  if (words.length <= 1) return words[0] ?? ''
  return `${words.slice(0, -1).join(', ')} and ${words[words.length - 1]}`
}

export function networksPhrase(platforms: string[]): string {
  const names = [...new Set(platforms.map((p) => NETWORK_NAMES[p] ?? p.charAt(0).toUpperCase() + p.slice(1)))]
  return names.length ? joinWords(names) : 'the chosen accounts'
}

/** The page's state sentence: "One of two automations is on. 3 runs this month." */
export function stateSentence(total: number, enabled: number, runsThisMonth: number): string {
  const runs = `${runsThisMonth.toLocaleString('en-US')} ${runsThisMonth === 1 ? 'run' : 'runs'} this month.`
  if (total === 0) return 'No automations yet.'
  let first: string
  if (total === 1) first = enabled ? 'Your automation is on.' : 'Your automation is off.'
  else if (enabled === total) first = total === 2 ? 'Both automations are on.' : `All ${countedLower(total)} automations are on.`
  else if (enabled === 0) first = total === 2 ? 'Neither automation is on.' : `None of ${countedLower(total)} automations is on.`
  else first = `${counted(enabled)} of ${countedLower(total)} automations ${enabled === 1 ? 'is' : 'are'} on.`
  return `${first} ${runs}`
}

export interface SentenceParts {
  trigger_type: TriggerType
  feedName?: string | null
  templateName?: string | null
  campaignTitle?: string | null
  promptCount: number
  prompt_mode: PromptMode
  platforms: string[]
  schedule_mode: ScheduleMode
  hold_for_approval: boolean
  writer?: Writer
}

/** Mirrors Automation#summary on the server. */
export function sentenceFor(p: SentenceParts): string {
  const trigger = p.trigger_type === 'webhook' ? 'a webhook arrives' : `a new item appears in ${p.feedName || 'the chosen feed'}`
  const agents = p.writer === 'agents'
  let prompt = ''
  if (p.promptCount === 1) prompt = ' using its prompt'
  else if (p.promptCount > 1) prompt = p.prompt_mode === 'rotate' ? ` using each of its ${p.promptCount} prompts in turn` : ' using its first prompt only'
  const networks = networksPhrase(p.platforms)
  let schedule: string
  if (p.hold_for_approval || agents) schedule = `hold it for approval before it goes to ${networks}`
  else if (p.schedule_mode === 'immediately') schedule = `post it on ${networks} straight away`
  else if (p.schedule_mode === 'next_weekday_9am') schedule = `schedule it on ${networks} at 9:00 AM the next weekday`
  else schedule = `schedule it on ${networks} at the next open slot on the calendar`
  return [
    `When ${trigger}, make an image from the ${p.templateName || 'chosen'} template`,
    `${agents ? 'have agents write' : 'write'} a post from ${p.campaignTitle || 'the chosen campaign'}${agents ? '' : prompt}`,
    `attach the image, and ${schedule}.`,
  ].join(', ')
}

/** "Dec 10" in the workspace's time zone. */
export function shortDate(iso: string, timeZone?: string): string {
  return new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', timeZone }).format(new Date(iso))
}

/** "Dec 11, 9:30 AM" in the workspace's time zone. */
export function dateTime(iso: string, timeZone?: string): string {
  return new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit', timeZone }).format(new Date(iso))
}

/** The list row's run line: "Last ran Dec 10 · 3 runs" or "No runs yet". */
export function lastRunLine(lastRunAt: string | null, runCount: number, timeZone?: string): string {
  if (!lastRunAt || runCount === 0) return 'No runs yet'
  return `Last ran ${shortDate(lastRunAt, timeZone)} · ${runCount.toLocaleString('en-US')} ${runCount === 1 ? 'run' : 'runs'}`
}

export interface RunLike {
  status: RunStatus
  test: boolean
  scheduled_for: string | null
  failed_step: number | null
  error: string | null
  platforms: string[]
}

/** What a run produced, or why it stopped (spec 7.2, Recent runs). */
export function runOutcome(run: RunLike, timeZone?: string): string {
  const where = run.platforms.length ? ` on ${networksPhrase(run.platforms)}` : ''
  switch (run.status) {
    case 'failed': {
      const step = run.failed_step ? `step ${run.failed_step} (${STEP_NAMES[run.failed_step] ?? 'unknown'})` : 'a step'
      return `Stopped at ${step}: ${run.error ?? 'something went wrong.'}`
    }
    case 'scheduled':
      return run.scheduled_for ? `Scheduled for ${dateTime(run.scheduled_for, timeZone)}${where}` : `Posted${where}`
    case 'held':
      return 'Waiting for approval in Drafts'
    case 'drafted':
      return run.test ? 'Test: saved as a draft, nothing scheduled' : `Saved as a draft. ${run.error ?? ''}`.trim()
    default:
      return 'Running…'
  }
}

/** The middle line of a run: "Dec 10 · image made, post written". */
export function runProgress(run: RunLike & { created_at: string }, timeZone?: string): string {
  const date = shortDate(run.created_at, timeZone)
  const label = run.test ? `${date} · test` : date
  if (run.status === 'running') return `${label} · working`
  if (run.status === 'failed') {
    const done = run.failed_step && run.failed_step > 2 ? ' · image made' : ''
    return `${label}${done}`
  }
  return `${label} · image made, post written`
}
