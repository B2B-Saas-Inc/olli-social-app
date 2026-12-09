// People and companies tagged in a post. The text keeps each one as a token,
// "@[Name](mention:<id>)", naming a profile in the workspace's mention
// directory. The editor shows the name; each network gets its own tag when the
// post is published (app/services/mentions/renderer.rb does the same there).
import type { SocialPlatform } from '@/types'

export interface MentionIdentities {
  linkedin_urn?: string
  linkedin_name?: string
  twitter_handle?: string
  bluesky_handle?: string
  bluesky_did?: string
  threads_username?: string
  instagram_username?: string
}

export interface MentionProfile {
  id: string
  key: string
  name: string
  kind: 'person' | 'organization'
  avatar_url: string | null
  identities: MentionIdentities
}

export interface MentionSuggestion extends Omit<MentionProfile, 'id'> {
  id?: string | null
  source: 'mention' | 'user' | 'company' | 'tracked_profile' | 'bluesky' | 'linkedin'
}

export type MentionLookup = (id: string) => MentionProfile | undefined

const TOKEN_SOURCE = String.raw`@\[((?:\\.|[^\\\]\n])*)\]\(mention:([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\)`
const tokens = () => new RegExp(TOKEN_SOURCE, 'g')

const unescape = (name: string) => name.replace(/\\(.)/g, '$1')
const escapeName = (name: string) => name.replace(/[\\\]\n]/g, (c) => (c === '\n' ? ' ' : `\\${c}`))

export function mentionToken(profile: Pick<MentionProfile, 'id' | 'name'>): string {
  return `@[${escapeName(profile.name)}](mention:${profile.id})`
}

export interface MentionSpan {
  /** Where the token starts and ends in the stored text. */
  start: number
  end: number
  id: string
  name: string
}

export function parseMentions(text: string): MentionSpan[] {
  return Array.from(text.matchAll(tokens()), (m) => ({
    start: m.index, end: m.index + m[0].length, id: (m[2] ?? '').toLowerCase(), name: unescape(m[1] ?? ''),
  }))
}

export function mentionIds(...texts: string[]): string[] {
  return [...new Set(texts.flatMap((text) => parseMentions(text).map((m) => m.id)))]
}

// ── What the app knows about each profile ──
// Filled as profiles load or are picked (useMentionDirectory), so that the
// length checks in composer.ts can count each network's text.

const known = new Map<string, MentionProfile>()

export function rememberMentions(profiles: MentionProfile[]): void {
  for (const profile of profiles) known.set(profile.id.toLowerCase(), profile)
}

export const knownMention: MentionLookup = (id) => known.get(id.toLowerCase())

const HANDLES: Partial<Record<SocialPlatform, keyof MentionIdentities>> = {
  twitter: 'twitter_handle', threads: 'threads_username', instagram: 'instagram_username',
}

export function identityOn(profile: MentionProfile | undefined, platform: SocialPlatform): boolean {
  const ids = profile?.identities
  if (!ids) return false
  if (platform === 'linkedin') return !!ids.linkedin_urn
  if (platform === 'bluesky') return !!(ids.bluesky_did && ids.bluesky_handle)
  const field = HANDLES[platform]
  return !!field && !!ids[field]
}

function written(platform: SocialPlatform, span: MentionSpan, lookup: MentionLookup): string {
  const profile = lookup(span.id)
  const name = profile?.name || span.name
  if (!profile || !identityOn(profile, platform)) return name
  if (platform === 'linkedin') return profile.identities.linkedin_name || name
  if (platform === 'bluesky') return `@${profile.identities.bluesky_handle}`
  return `@${profile.identities[HANDLES[platform] as keyof MentionIdentities]}`
}

/** The text as the network shows it: a handle where it has one, the name otherwise. */
export function renderMentions(platform: SocialPlatform, text: string, lookup: MentionLookup = knownMention): string {
  return text.replace(tokens(), (...m) => written(platform, { start: 0, end: 0, id: String(m[2]).toLowerCase(), name: unescape(String(m[1])) }, lookup))
}

/** Each token as the name it shows: for previews, copying and the editor. */
export function displayText(text: string): string {
  return text.replace(tokens(), (_, name: string) => unescape(name))
}

/** Names the network will show as plain text, because it has no identity for them. */
export function untaggedMentions(platform: SocialPlatform, text: string, lookup: MentionLookup = knownMention): string[] {
  return [...new Set(parseMentions(text).filter((m) => !identityOn(lookup(m.id), platform)).map((m) => lookup(m.id)?.name || m.name))]
}

// ── Editing ──
// The textarea holds the display text, where each token is its name. Edits are
// carried back to the stored text; a tag that an edit cuts into is untagged,
// and one that a deletion cuts into is removed whole.

export interface DisplayMention { start: number; end: number; id: string; name: string }
export interface DisplayModel { text: string; mentions: DisplayMention[] }

export function toDisplay(markup: string): DisplayModel {
  let text = ''
  let last = 0
  const mentions: DisplayMention[] = []
  for (const span of parseMentions(markup)) {
    text += markup.slice(last, span.start)
    mentions.push({ start: text.length, end: text.length + span.name.length, id: span.id, name: span.name })
    text += span.name
    last = span.end
  }
  return { text: text + markup.slice(last), mentions }
}

/** The stored text for display text [from, to), with tags cut at the edges kept as plain text. */
function markupBetween(markup: string, model: DisplayModel, from: number, to: number): string {
  const spans = parseMentions(markup)
  let out = ''
  let display = 0
  let index = 0
  for (const [i, span] of spans.entries()) {
    const shown = model.mentions[i] as DisplayMention
    // Plain text before this tag.
    out += markup.slice(index, span.start).slice(Math.max(0, from - display), Math.max(0, to - display))
    if (shown.start >= from && shown.end <= to) out += markup.slice(span.start, span.end)
    else if (shown.end > from && shown.start < to) out += shown.name.slice(Math.max(0, from - shown.start), to - shown.start)
    display = shown.end
    index = span.end
  }
  out += markup.slice(index).slice(Math.max(0, from - display), Math.max(0, to - display))
  return out
}

/**
 * caret: where the caret is after the edit. The changed text ends there, which
 * tells "Ann" with an A typed before it from one with an A typed inside it.
 */
export function applyDisplayEdit(markup: string, nextDisplay: string, caret?: number): string {
  const model = toDisplay(markup)
  const before = model.text
  if (before === nextDisplay) return markup
  const most = Math.min(before.length, nextDisplay.length)
  let suffix = 0
  const suffixLimit = caret === undefined ? most : Math.min(most, nextDisplay.length - Math.min(caret, nextDisplay.length))
  while (suffix < suffixLimit && before[before.length - 1 - suffix] === nextDisplay[nextDisplay.length - 1 - suffix]) suffix++
  let prefix = 0
  while (prefix < most - suffix && before[prefix] === nextDisplay[prefix]) prefix++

  let from = prefix
  let to = before.length - suffix
  const inserted = nextDisplay.slice(prefix, nextDisplay.length - suffix)
  if (!inserted) {
    // A deletion that reaches into a tag takes the whole tag with it.
    for (const m of model.mentions) {
      if (m.start < from && m.end > from) from = m.start
      if (m.start < to && m.end > to) to = m.end
    }
  }
  return markupBetween(markup, model, 0, from) + inserted + markupBetween(markup, model, to, before.length)
}

/** Replaces display text [from, to), the typed "@query", with a tag and a space. */
export function insertMention(markup: string, from: number, to: number, profile: Pick<MentionProfile, 'id' | 'name'>): { markup: string; caret: number } {
  const model = toDisplay(markup)
  const after = markupBetween(markup, model, to, model.text.length)
  const space = after.startsWith(' ') || after.startsWith('\n') ? '' : ' '
  return {
    markup: markupBetween(markup, model, 0, from) + mentionToken(profile) + space + after,
    caret: from + profile.name.length + 1,
  }
}

/** The "@query" being typed just before the caret, if any. */
export function mentionQuery(display: DisplayModel, caret: number): { from: number; query: string } | null {
  const before = display.text.slice(0, caret)
  const match = before.match(/(?:^|[\s([{"'“‘])@((?:[\p{L}\p{N}_.'-]+ ?){0,3})$/u)
  if (!match) return null
  const query = match[1] ?? ''
  const from = caret - query.length - 1
  if (display.mentions.some((m) => from >= m.start && from < m.end)) return null
  return { from, query }
}
