// Spec 6.3 and 16: the Feed card's automation mark and picture alt text.

export interface AutomationPost {
  state: 'scheduled' | 'posted' | 'held'
  at: string | null
}

function day(iso: string, timeZone?: string): string {
  return new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', timeZone }).format(new Date(iso))
}

/** What an automation did with an item, in the card's words. */
export function automationMarkText(post: AutomationPost, timeZone?: string): string {
  if (post.state === 'posted' && post.at) return `Posted ${day(post.at, timeZone)} by an automation`
  if (post.state === 'held') return 'An automation has written a post from it, waiting for approval'
  if (post.at) return `An automation has already scheduled a post from it for ${day(post.at, timeZone)}`
  return 'An automation has already scheduled a post from it'
}

function host(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./, '')
  } catch {
    return url
  }
}

/** The page's own description of its picture, or where the picture is from. */
export function pictureAlt(item: { image_alt?: string | null; site_name?: string | null; url: string }): string {
  const own = item.image_alt?.trim()
  if (own) return own
  return `Preview image from ${item.site_name?.trim() || host(item.url)}`
}
