/** The time the scheduling agent suggested for a draft. Nothing is scheduled from it. */
export interface ScheduleSuggestion {
  at?: string
  reason?: string
  holiday?: string
  agent_run_id?: string
}

/** The draft's suggestion while its time is still ahead, or null. */
export function liveSuggestion(suggestion: ScheduleSuggestion | null | undefined, now: Date = new Date()): ScheduleSuggestion | null {
  if (!suggestion?.at) return null
  const at = Date.parse(suggestion.at)
  return Number.isNaN(at) || at <= now.getTime() ? null : suggestion
}

/** "Olli suggests Tue, Dec 22, 9:30 AM." in the reader's time zone, or in +timeZone+. */
export function suggestionLine(suggestion: ScheduleSuggestion, timeZone?: string): string {
  const when = new Date(suggestion.at ?? '').toLocaleString('en-US', {
    weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit', timeZone,
  })
  return `Olli suggests ${when}.`
}
