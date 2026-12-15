// A figure's change against the window of the same length before it, in two
// forms: the real change ("+120", "−3") and the relative one ("+37%").

export type Direction = 'up' | 'down' | 'flat'

export interface PeriodChange {
  direction: Direction
  /** The real change, signed: "+120", "−3" or "0". */
  amount: string
  /** The relative change, "+37%"; "New" when the previous period had none; null when nothing changed from zero. */
  percent: string | null
  /** The whole change in words, for screen readers and the tooltip. */
  sentence: string
}

const MINUS = '−'
const count = (n: number) => Math.abs(n).toLocaleString('en-US')
const signed = (n: number) => (n > 0 ? `+${count(n)}` : n < 0 ? `${MINUS}${count(n)}` : '0')

// Whole percents; under one percent says so rather than rounding to 0%.
function relative(delta: number, previous: number): string {
  const percent = (Math.abs(delta) / previous) * 100
  const shown = percent < 1 ? '<1' : Math.round(percent).toLocaleString('en-US')
  return `${delta > 0 ? '+' : MINUS}${shown}%`
}

/**
 * The change from previous to current. Null when either side is unknown: a
 * card with no honest previous value shows no comparison.
 */
export function periodChange(current: number | null | undefined, previous: number | null | undefined, against = 'the previous period'): PeriodChange | null {
  if (current == null || previous == null) return null

  const delta = current - previous
  if (delta === 0) {
    return { direction: 'flat', amount: '0', percent: previous === 0 ? null : '0%', sentence: `No change on ${against}` }
  }

  const direction: Direction = delta > 0 ? 'up' : 'down'
  const percent = previous === 0 ? 'New' : relative(delta, previous)
  const words = `${direction === 'up' ? 'Up' : 'Down'} ${count(delta)}`
  const sentence = previous === 0
    ? `${words} on ${against}, which had none`
    : `${words}, ${percent.replace(/^[+−]/, '')}, on ${against}`
  return { direction, amount: signed(delta), percent, sentence }
}
