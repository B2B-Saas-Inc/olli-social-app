import type { SocialAccount, SocialPlatform } from '@/types'

export const PLATFORM_NAMES: Record<SocialPlatform, string> = {
  linkedin: 'LinkedIn',
  twitter: 'X',
  facebook: 'Facebook',
  instagram: 'Instagram',
}

export const PLATFORM_TEXT_LIMITS: Record<SocialPlatform, number> = {
  linkedin: 3000,
  twitter: 280,
  facebook: 63206,
  instagram: 2200,
}

export function accountKind(account: Pick<SocialAccount, 'platform' | 'account_type'>): string {
  if (account.account_type === 'personal') return account.platform === 'instagram' ? 'Creator' : 'Personal'
  return account.platform === 'twitter' || account.platform === 'instagram' ? 'Company' : 'Company page'
}

export function accountLabel(account: SocialAccount): string {
  return `${PLATFORM_NAMES[account.platform]}: ${account.name} (${accountKind(account)})`
}

/** X counts a link as 23 characters and most non-Latin characters as two. */
export function postLength(platform: SocialPlatform, text: string): number {
  if (platform !== 'twitter') return [...text].length

  const links = text.match(/https?:\/\/\S+/g)?.length ?? 0
  const rest = text.replace(/https?:\/\/\S+/g, '')
  let total = links * 23
  for (const segment of graphemes(rest)) {
    const points = [...segment].map((c) => c.codePointAt(0) as number)
    if (/\p{Extended_Pictographic}/u.test(segment) && (points[0] ?? 0) > 8247) total += 2
    else total += points.reduce((sum, p) => sum + (isNarrow(p) ? 1 : 2), 0)
  }
  return total
}

function graphemes(text: string): string[] {
  // Intl.Segmenter is newer than this project's TypeScript lib target.
  const Segmenter = (Intl as unknown as {
    Segmenter?: new () => { segment(input: string): Iterable<{ segment: string }> }
  }).Segmenter
  return Segmenter ? Array.from(new Segmenter().segment(text), (s) => s.segment) : [...text]
}

function isNarrow(point: number): boolean {
  return point <= 4351 || (point >= 8192 && point <= 8205) || (point >= 8208 && point <= 8223) || (point >= 8242 && point <= 8247)
}

/** Why this post cannot go to this account, or null when it can. */
export function postProblem(account: SocialAccount, text: string, hasImage: boolean): string | null {
  const name = PLATFORM_NAMES[account.platform]
  if (account.needs_reconnect) return `${account.name} needs to be reconnected.`
  if (account.platform === 'instagram' && !hasImage) return 'Instagram posts need a JPEG image.'
  if (account.platform !== 'instagram' && !text.trim()) return `${name} posts need some text.`

  const length = postLength(account.platform, text)
  const limit = PLATFORM_TEXT_LIMITS[account.platform]
  return length > limit ? `${name} allows ${limit} characters; this post has ${length}.` : null
}

/** Why these accounts cannot share one post, or null when they can. */
export function selectionProblem(accounts: Pick<SocialAccount, 'platform'>[]): string | null {
  const onX = accounts.filter((a) => a.platform === 'twitter').length
  return onX > 1 ? 'X does not allow the same post from more than one account. Choose one X account.' : null
}

/** Value for a datetime-local input, in the viewer's time zone. */
export function toLocalInput(value: string | Date): string {
  const date = new Date(value)
  const local = new Date(date.getTime() - date.getTimezoneOffset() * 60_000)
  return local.toISOString().slice(0, 16)
}

/** A datetime-local value read as the viewer's time, with its offset made explicit. */
export function fromLocalInput(value: string): string {
  return new Date(value).toISOString()
}
