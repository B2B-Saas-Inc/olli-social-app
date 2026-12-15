// Pure helpers for post previews: how each network cuts long text, and which words
// it shows as links. Kept free of React so they can be tested on their own.

export interface PreviewSegment { kind: 'text' | 'link'; text: string }

// Characters and lines shown before the network adds "more". Networks change these,
// so they are close likenesses, not exact copies.
const SEE_MORE: Record<string, { chars: number; lines: number }> = {
  linkedin: { chars: 210, lines: 3 },
  facebook: { chars: 480, lines: 5 },
  instagram: { chars: 125, lines: 2 },
  youtube: { chars: 160, lines: 3 },
}

/** Where the network cuts the text before its "more" link, or null when it shows all of it. */
export function seeMoreCut(text: string, platform: string | null | undefined): number | null {
  const rule = platform ? SEE_MORE[platform] : undefined
  if (!rule) return null
  let cut = text.length > rule.chars ? rule.chars : null
  let index = -1
  for (let line = 0; line < rule.lines; line++) {
    index = text.indexOf('\n', index + 1)
    if (index === -1) break
  }
  if (index !== -1 && index < text.length - 1 && (cut == null || index < cut)) cut = index
  if (cut == null) return null
  // Cut at a word boundary, as the networks do.
  const space = text.lastIndexOf(' ', cut)
  return space > cut - 20 && space > 0 ? space : cut
}

const LINKISH = /(https?:\/\/[^\s]+|www\.[^\s]+|(?<![\w@])[#@][\p{L}\p{N}_.]+)/gu

/** The text split into plain runs and the runs a network shows as links (URLs, hashtags, mentions). */
export function previewSegments(text: string): PreviewSegment[] {
  const out: PreviewSegment[] = []
  let last = 0
  for (const match of text.matchAll(LINKISH)) {
    const start = match.index ?? 0
    let word = match[0]
    // A sentence's full stop or closing bracket is not part of the link.
    const trail = /[.,;:!?)\]]+$/.exec(word)?.[0] ?? ''
    word = word.slice(0, word.length - trail.length)
    if (start > last) out.push({ kind: 'text', text: text.slice(last, start) })
    out.push({ kind: 'link', text: word })
    last = start + word.length
  }
  if (last < text.length) out.push({ kind: 'text', text: text.slice(last) })
  return out
}

/** The first web address in the text, for its link card. */
export function firstUrl(text: string): string | null {
  const match = /https?:\/\/[^\s]+/.exec(text)
  return match ? match[0].replace(/[.,;:!?)\]]+$/, '') : null
}

/** "example.com" from a web address, for a link card with no site name. */
export function linkHost(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./, '')
  } catch {
    return url
  }
}
