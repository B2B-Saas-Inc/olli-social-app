// Filling a template from an RSS item: {{token}} binding on text and image
// layers. The server keeps the same token list (Studio::TemplateSchema::FEED_TOKENS);
// docs/studio-feed-fields.md describes them for people.
import type { FillValue, FillValues, StudioDefinition, StudioFeedItem, StudioField, StudioLayer } from './types.ts'

export const FEED_TOKENS = [
  { token: 'title', label: 'Title', description: "The item's headline." },
  { token: 'description', label: 'Description', description: 'The summary or opening text, without HTML.' },
  { token: 'link', label: 'Link', description: "The item's web address." },
  { token: 'author', label: 'Author', description: 'The writer, from <author>, <dc:creator> or Atom <author>.' },
  { token: 'published_at', label: 'Date', description: 'When it was published, e.g. "Dec 8, 2026".' },
  { token: 'feed_name', label: 'Feed name', description: 'The name of the feed it came from.' },
  { token: 'image', label: 'Image', description: "The item's picture: media:content, the enclosure, or the page's og:image. Image layers only." },
] as const

export type FeedToken = (typeof FEED_TOKENS)[number]['token']

/** Post text when the template does not say: the item's headline (its link is added on export). */
export const DEFAULT_CAPTION_BIND = '{{title}}'

const TOKEN = /\{\{\s*([a-z_]+)\s*\}\}/gi
const ELLIPSIS = '…'
const KNOWN = new Set<string>(FEED_TOKENS.map((t) => t.token))

export interface FeedFillOptions {
  /** For {{published_at}}; the browser's own when left out. */
  locale?: string
  timeZone?: string
}

/** The tokens a binding names, lower-cased, in order. */
export function tokensIn(bind: string | undefined | null): string[] {
  if (!bind) return []
  return Array.from(bind.matchAll(TOKEN), (m) => (m[1] ?? '').toLowerCase())
}

/** True when the text names at least one {{token}}. */
export function hasTokens(bind: string | undefined | null): boolean {
  return tokensIn(bind).length > 0
}

export function formatDate(iso: string | null | undefined, options: FeedFillOptions = {}): string {
  if (!iso) return ''
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return ''
  return new Intl.DateTimeFormat(options.locale, {
    month: 'short', day: 'numeric', year: 'numeric', ...(options.timeZone && { timeZone: options.timeZone }),
  }).format(date)
}

/** A token's text for one item; empty for an unknown token, a missing value or {{image}}. */
export function tokenText(item: StudioFeedItem, token: string, options: FeedFillOptions = {}): string {
  switch (token) {
    case 'title': return clean(item.title)
    case 'description': return clean(item.description)
    case 'link': return clean(item.link)
    case 'author': return clean(item.author)
    case 'published_at': return formatDate(item.published_at, options)
    case 'feed_name': return clean(item.feed_name)
    default: return ''
  }
}

export interface FilledText {
  text: string
  /** Tokens that were unknown or empty for this item. */
  missing: string[]
  /** How many tokens had a value. Zero means nothing came from the item. */
  filled: number
}

// Text between tokens with no letters or digits, such as " • " or ", ".
const SEPARATOR = /^[^\p{L}\p{N}]*$/u

type Part = { kind: 'text'; text: string } | { kind: 'token'; name: string; value: string }

/**
 * Replaces every {{token}} with the item's value. An empty token is left out
 * with what joins it to the rest: a label in words before it ("by {{author}}")
 * and one separator (" • "): the one before it, or after it when nothing
 * before it was kept. So
 * "{{published_at}} • {{author}}" gives "Dec 9, 2026" when there is no author.
 */
export function fillTokens(bind: string, item: StudioFeedItem, options: FeedFillOptions = {}): FilledText {
  const parts: Part[] = []
  let last = 0
  for (const match of bind.matchAll(TOKEN)) {
    const name = (match[1] ?? '').toLowerCase()
    parts.push({ kind: 'text', text: bind.slice(last, match.index) })
    parts.push({ kind: 'token', name, value: KNOWN.has(name) ? tokenText(item, name, options) : '' })
    last = (match.index ?? 0) + match[0].length
  }
  parts.push({ kind: 'text', text: bind.slice(last) })

  const missing: string[] = []
  let filled = 0
  // Parts alternate text, token, text, ...: tokens sit at odd indexes.
  for (let i = 1; i < parts.length; i += 2) {
    const token = parts[i] as Extract<Part, { kind: 'token' }>
    if (token.value) {
      filled += 1
      continue
    }
    missing.push(token.name)
    const before = parts[i - 1] as Extract<Part, { kind: 'text' }>
    const after = parts[i + 1] as Extract<Part, { kind: 'text' }>
    const label = !SEPARATOR.test(before.text)
    if (label || filled > 0) before.text = ''
    // Nothing kept before it: the separator after it would lead the line.
    if (filled === 0 && i + 2 < parts.length && SEPARATOR.test(after.text)) after.text = ''
  }

  const text = parts.map((part) => (part.kind === 'text' ? part.text : part.value)).join('')
  return { text: text.replace(/\s+/g, ' ').trim(), missing, filled }
}

/**
 * Text cut to at most +max+ characters, at a word break when one is near,
 * ending with an ellipsis. The canvas fits what is left to the box.
 */
export function clipText(text: string, max: number | undefined): string {
  const chars = Array.from(text)
  if (!max || chars.length <= max) return text
  if (max <= 1) return ELLIPSIS.slice(0, max)
  const head = chars.slice(0, max - 1).join('')
  const space = head.lastIndexOf(' ')
  const cut = space >= head.length * 0.6 ? head.slice(0, space) : head
  return cut.replace(/[\s.,;:!?\-–—]+$/u, '') + ELLIPSIS
}

export interface FeedFill {
  /** The values to show: the person's current values with the bound fields replaced. */
  values: FillValues
  /** Bound fields the item had nothing for, and what they show instead. */
  missing: { key: string; label: string; tokens: string[]; shows: 'sample' | 'hidden' | 'rest' }[]
  /** Fields the item filled. */
  filled: string[]
}

/**
 * Fills every bound field of a template from one RSS item. Text fields take
 * their binding with the tokens replaced, cut to the field's length; an
 * image field takes the item's picture. When any token in a binding is
 * unknown or empty, the layer follows its if_empty: the template's own
 * content (sample) or nothing (hide). Unbound fields keep their value.
 */
export function feedValues(
  definition: Pick<StudioDefinition, 'layers' | 'fields' | 'caption'>,
  item: StudioFeedItem,
  current: FillValues = {},
  options: FeedFillOptions = {},
): FeedFill {
  const values: FillValues = { ...current }
  const result: FeedFill = { values, missing: [], filled: [] }

  for (const field of definition.fields) {
    const binding = bindingFor(definition, field)
    if (!binding) continue
    const { bind, ifEmpty, layer } = binding

    let value: FillValue | undefined
    let missingTokens: string[] = []
    if (field.kind === 'image') {
      if (item.has_image) value = { feed_item_id: item.id }
      else missingTokens = ['image']
    } else {
      const filled = fillTokens(bind, item, options)
      if (filled.filled > 0 && filled.text) {
        value = clipText(filled.text, field.max_chars)
        // Some tokens were empty and were left out of the text.
        if (filled.missing.length) result.missing.push({ key: field.key, label: field.label, tokens: filled.missing, shows: 'rest' })
      } else {
        missingTokens = filled.missing.length ? filled.missing : tokensIn(bind)
      }
    }

    if (value !== undefined) {
      values[field.key] = value
      result.filled.push(field.key)
      continue
    }

    const fallback = ifEmpty === 'hide' ? { hidden: true as const } : sampleValue(definition, field, layer)
    if (fallback === undefined) delete values[field.key]
    else values[field.key] = fallback
    result.missing.push({ key: field.key, label: field.label, tokens: missingTokens, shows: ifEmpty === 'hide' ? 'hidden' : 'sample' })
  }
  return result
}

interface Binding {
  bind: string
  ifEmpty: 'sample' | 'hide'
  layer: StudioLayer | null
}

// The binding a field follows: the first bound layer showing it, or for the
// post text the caption's own binding or the default.
function bindingFor(definition: Pick<StudioDefinition, 'layers' | 'caption'>, field: StudioField): Binding | null {
  if (field.key === 'caption' && definition.caption) {
    return { bind: definition.caption.bind || DEFAULT_CAPTION_BIND, ifEmpty: 'sample', layer: null }
  }
  for (const layer of definition.layers) {
    if (layer.type === 'shape' || layer.field !== field.key || !layer.bind) continue
    if (layer.type === 'image' ? !tokensIn(layer.bind).includes('image') : !hasTokens(layer.bind)) continue
    return { bind: layer.bind, ifEmpty: layer.if_empty ?? 'sample', layer }
  }
  return null
}

// The template's own words or picture for a field.
function sampleValue(
  definition: Pick<StudioDefinition, 'caption'>, field: StudioField, layer: StudioLayer | null,
): FillValue | undefined {
  if (field.key === 'caption') return definition.caption?.text ?? ''
  if (layer?.type === 'text') return layer.text
  if (layer?.type === 'image' && layer.asset_id) return { asset_id: layer.asset_id }
  return undefined
}

function clean(value: string | null | undefined): string {
  return (value ?? '').replace(/\s+/g, ' ').trim()
}
