// What the member import screens say, kept apart from the components so the
// wording and the arithmetic can be tested. Every figure comes from the API,
// which reads prices and prorations from Stripe.

import type { DirectoryPerson, ImportPreview } from '../api/memberImport'

export function formatMoney(cents: number, currency = 'usd'): string {
  return new Intl.NumberFormat('en-US', { style: 'currency', currency: currency.toUpperCase() }).format(cents / 100)
}

function plural(count: number, one: string, many = `${one}s`): string {
  return `${count} ${count === 1 ? one : many}`
}

const SKIP_REASONS: Record<string, [string, string]> = {
  member: ['already a member', 'already members'],
  invited: ['already invited', 'already invited'],
  bot: ['bot or app', 'bots and apps'],
  guest: ['guest', 'guests'],
  deactivated: ['deactivated account', 'deactivated accounts'],
  suspended: ['suspended account', 'suspended accounts'],
  archived: ['archived account', 'archived accounts'],
  no_email: ['without an email address', 'without an email address'],
}

// "Not shown: 2 already members, 1 guest." or '' when nothing was left out.
export function skippedSummary(skipped: Record<string, number>): string {
  const parts = Object.entries(SKIP_REASONS)
    .filter(([reason]) => (skipped[reason] ?? 0) > 0)
    .map(([reason, [one, many]]) => {
      const count = skipped[reason]
      return `${count} ${count === 1 ? one : many}`
    })
  return parts.length ? `Not shown: ${parts.join(', ')}.` : ''
}

export function filterPeople(people: DirectoryPerson[], query: string): DirectoryPerson[] {
  const needle = query.trim().toLowerCase()
  if (!needle) return people
  return people.filter((person) => person.name.toLowerCase().includes(needle) || person.email.includes(needle))
}

export interface ReviewLine {
  label: string
  amount: string
  emphasis?: boolean
}

export interface SeatReview {
  summary: string
  detail: string | null
  lines: ReviewLine[]
  confirmLabel: string
  blocked: boolean
}

function shortDate(iso: string | null): string | null {
  if (!iso) return null
  return new Date(iso).toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' })
}

// The confirmation for an import: how seats change, and on a plan that bills
// per seat, the price of one, the new recurring total and what is charged now.
export function seatReview(preview: ImportPreview): SeatReview {
  const { seats, billing } = preview
  const adding = seats.adding
  const invite = `Invite ${plural(adding, 'person', 'people')}`

  if (adding === 0) {
    return { summary: 'Everyone you picked is already a member or invited.', detail: null, lines: [], confirmLabel: invite, blocked: true }
  }

  if (seats.refusal) {
    return { summary: seats.refusal, detail: null, lines: [], confirmLabel: invite, blocked: true }
  }

  if (!billing) {
    const summary = seats.cap === null
      ? 'Your plan has no seat limit, so billing doesn’t change.'
      : `You’ll be using ${seats.needed} of ${plural(seats.cap, 'seat')}, so billing doesn’t change.`
    return { summary, detail: null, lines: [], confirmLabel: invite, blocked: false }
  }

  const money = (cents: number) => formatMoney(cents, billing.currency)
  const per = billing.interval === 'year' ? 'year' : 'month'
  const renews = shortDate(billing.renews_at)

  const summary = `Your plan includes ${plural(billing.included, 'seat')}. Adding ${plural(adding, 'person', 'people')} ` +
    `brings you to ${billing.quantity} seats, ${billing.extra_seats} more than it includes.`
  const detail = `Each extra seat costs ${money(billing.seat_price_cents)} a ${per}.`

  const lines: ReviewLine[] = [
    { label: 'Credit for the unused part of your current plan', amount: `−${money(billing.credit_cents)}` },
    { label: `${billing.quantity} seats for the rest of this billing period`, amount: money(billing.charge_cents) },
    { label: 'Charged today to the card on file', amount: money(billing.due_today_cents), emphasis: true },
    { label: renews ? `Then each ${per}, from ${renews}` : `Then each ${per}`, amount: money(billing.new_total_cents) },
  ]

  const confirmLabel = billing.due_today_cents > 0
    ? `Pay ${money(billing.due_today_cents)} and invite ${adding}`
    : `Add seats and invite ${adding}`

  return { summary, detail, lines, confirmLabel, blocked: false }
}

// The API's error code for a failed import, or null.
export function importErrorCode(error: unknown): string | null {
  const code = (error as { response?: { data?: { error?: { code?: unknown } } } })?.response?.data?.error?.code
  return typeof code === 'string' ? code : null
}
