export type Ask = 'like' | 'follow' | 'share' | 'send'
export type ContactStatus = 'pending' | 'sending' | 'awaiting_reply' | 'awaiting_follow' | 'delivered' | 'opted_out' | 'failed'

export interface CampaignInput {
  name: string
  social_account_id: string | null
  post_external_id: string | null
  post_title: string | null
  post_url: string | null
  keywords: string[]
  match_mode: 'contains' | 'exact'
  asks: Ask[]
  wait_for_reply: boolean
  opening_message: string | null
  follow_message: string | null
  message: string | null
  public_reply: string | null
  link_url: string | null
}

export const BLANK: CampaignInput = {
  name: '', social_account_id: null, post_external_id: null, post_title: null, post_url: null,
  keywords: [], match_mode: 'contains', asks: [], wait_for_reply: false,
  opening_message: 'Thanks for commenting! Reply YES and I’ll send it over.',
  follow_message: 'We’d love a follow if you find this useful. Reply here and I’ll send your link either way.',
  message: 'Here’s the guide you asked for:', link_url: null,
  public_reply: '{Just sent it|Just messaged you|Sent you a message|Sent}{!|.} {Check your DMs|Have a look in your DMs|Take a peek at your DMs}{!|.}',
}

export const inputOf = (campaign: CampaignInput): CampaignInput =>
  Object.fromEntries(Object.keys(BLANK).map((key) => [key, campaign[key as keyof CampaignInput]])) as unknown as CampaignInput

/** "Guide, link" as separate keywords. */
export const parseKeywords = (text: string): string[] =>
  text.split(',').map((word) => word.trim()).filter((word, i, all) =>
    word && all.findIndex((other) => other.toLowerCase() === word.toLowerCase()) === i)

/** Up to `max` wordings of "{Sent|Just sent it}!". The server picks one at random for each comment. */
export function replyExamples(text: string | null, max = 3): string[] {
  const wording = (n: number) => {
    let spun = text ?? ''
    while (/\{[^{}]*\}/.test(spun)) {
      spun = spun.replace(/\{([^{}]*)\}/g, (_, group: string) => {
        const options = group.split('|')
        return options[n % options.length] ?? ''
      })
    }
    return spun.trim()
  }
  return [...new Set(Array.from({ length: max }, (_, n) => wording(n)))].filter(Boolean)
}

const ASK_WORDS: [Ask, string][] = [
  ['like', 'like the post'], ['follow', 'follow us'], ['share', 'share the post'], ['send', 'send it to a friend'],
]

/** Only Instagram tells an app whether a person follows, and only once they have replied. */
export const checksFollow = (input: CampaignInput, platform?: string | null) => platform === 'instagram' && input.asks.includes('follow')
export const waitsForReply = (input: CampaignInput, platform?: string | null) => input.wait_for_reply || checksFollow(input, platform)

const sentence = (parts: string[]) =>
  parts.length < 3 ? parts.join(' and ') : `${parts.slice(0, -1).join(', ')}, and ${parts[parts.length - 1]}`

export interface Bubble { from: 'them' | 'you'; text: string; note?: string }

/** The private conversation someone will see. Mirrors CommentCampaign on the server. */
export function conversation(input: CampaignInput, platform?: string | null): Bubble[] {
  const asks = ASK_WORDS.filter(([ask]) => input.asks.includes(ask) && !(ask === 'follow' && checksFollow(input, platform)))
  const ask = asks.length ? `If you can, please ${sentence(asks.map(([, words]) => words))}.` : ''
  const join = (...parts: (string | null)[]) => parts.map((part) => part?.trim()).filter(Boolean).join('\n\n')
  const delivery = join(input.message, input.link_url)
  if (!waitsForReply(input, platform)) return [{ from: 'you', text: join(delivery, ask) }]

  const bubbles: Bubble[] = [{ from: 'you', text: join(input.opening_message, ask) }, { from: 'them', text: 'Yes' }]
  if (checksFollow(input, platform)) {
    bubbles.push({ from: 'you', text: join(input.follow_message), note: 'Only if they don’t follow you yet' }, { from: 'them', text: 'Done' })
  }
  return [...bubbles, { from: 'you', text: delivery }]
}

const STATUS: Record<ContactStatus, string> = {
  pending: 'Sending soon', sending: 'Sending', awaiting_reply: 'Waiting for their reply',
  awaiting_follow: 'Asked to follow', delivered: 'Link sent', opted_out: 'Asked to stop', failed: 'Not sent',
}
export const statusLabel = (status: ContactStatus) => STATUS[status]

export function countsLine({ commented, delivered, waiting, failed }: { commented: number; delivered: number; waiting: number; failed: number }) {
  if (!commented) return 'No one yet'
  return [`${commented} commented`, `${delivered} got the link`, waiting && `${waiting} waiting`, failed && `${failed} not sent`].filter(Boolean).join(', ')
}
