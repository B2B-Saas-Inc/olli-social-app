// The /support page talks to PostHog Support through the posthog.conversations
// API. These are the parts of that which do not need React or a running SDK.
import type { GetMessagesResponse, Message, Ticket } from 'posthog-js/lib/src/posthog-conversations-types'

export type { Message, Ticket }

const STATUS_LABELS: Record<string, string> = {
  new: 'New',
  open: 'Open',
  pending: 'Pending',
  on_hold: 'On hold',
  resolved: 'Resolved',
}

export function statusLabel(status: string): string {
  return STATUS_LABELS[status] ?? status
}

export function ticketPreview(ticket: Ticket, length = 80): string {
  const text = ticket.last_message?.replace(/\s+/g, ' ').trim()
  if (!text) return 'New ticket'
  return text.length > length ? `${text.slice(0, length)}...` : text
}

// Everyone who is not the customer is the support side: a teammate or the AI.
export function isFromCustomer(message: Message): boolean {
  return message.author_type === 'customer'
}

export function newTicketMessage(category: string, subject: string, description: string): string {
  return `[${category}] ${subject}\n\n${description}`
}

export function isRateLimited(error: unknown): boolean {
  return error instanceof Error && error.message.includes('Too many requests')
}

// A thread comes in pages. `after` asks for what follows the last message seen.
export async function loadThread(
  fetchPage: (after?: string) => Promise<GetMessagesResponse | null>,
  maxPages = 10
): Promise<{ messages: Message[]; unread: number }> {
  const seen = new Map<string, Message>()
  let after: string | undefined
  let unread = 0

  for (let page = 0; page < maxPages; page += 1) {
    const response = await fetchPage(after)
    if (!response) throw new Error('Support is not available')
    unread = response.unread_count
    const before = seen.size
    for (const message of response.messages) seen.set(message.id, message)
    after = response.messages[response.messages.length - 1]?.created_at
    if (!response.has_more || seen.size === before) break
  }

  // Internal notes are for the support team only
  return { messages: [...seen.values()].filter((message) => !message.is_private), unread }
}

const OWNER_KEY = 'olli_support_owner'

// PostHog keeps the key to a browser's tickets in local storage, and signing out
// does not clear it. Records who it belongs to, and answers true when that was
// someone else, whose tickets must not be shown to this user. The same user
// signing in again keeps their tickets.
export function claimSupportSession(
  userId: string,
  storage: Pick<Storage, 'getItem' | 'setItem'>
): boolean {
  const owner = storage.getItem(OWNER_KEY)
  storage.setItem(OWNER_KEY, userId)
  return owner !== null && owner !== userId
}
