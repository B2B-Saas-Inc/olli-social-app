// Compose stores workspace UUIDs; the editable text shows names only.
export interface MentionProfile {
  id: string
  name: string
  kind: 'person' | 'organization'
  identities: { linkedin_urn?: string }
}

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

export function displayText(text: string): string {
  return text.replace(tokens(), (_, name: string) => unescape(name))
}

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

export function tagSelection(markup: string, from: number, to: number, profile: MentionProfile) {
  const model = toDisplay(markup)
  if (model.text.slice(from, to) !== profile.name || model.mentions.some(m => m.start < to && m.end > from))
    throw new Error('Select an untagged name')
  return markupBetween(markup, model, 0, from) + mentionToken(profile) + markupBetween(markup, model, to, model.text.length)
}
