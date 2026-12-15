import type { StudioTheme } from './style.ts'
import type { FillValue, FillValues, ImageLayer, StudioDefinition, StudioField, StudioLayer, TextLayer } from './types.ts'

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
const MAX_TEXT = 2000

/** The template's own words and pictures, as a starting point for the form. */
export function initialValues(definition: StudioDefinition): FillValues {
  const values: FillValues = {}
  for (const field of definition.fields) {
    if (field.key === 'caption' && definition.caption) {
      values[field.key] = definition.caption.text
      continue
    }
    const layer = definition.layers.find((l) => l.type !== 'shape' && l.field === field.key)
    if (layer?.type === 'text') values[field.key] = layer.text
    if (layer?.type === 'image' && layer.asset_id) values[field.key] = { asset_id: layer.asset_id }
  }
  return values
}

/** Images drawn from an RSS item are keyed apart from Library asset ids. */
const FEED_PREFIX = 'feed:'

export function isHidden(value: FillValue | undefined): value is { hidden: true } {
  return !!value && typeof value === 'object' && 'hidden' in value && value.hidden === true
}

/** A layer whose field a feed item left empty, with "hide" chosen for that case. */
export function layerHidden(layer: StudioLayer, values: FillValues): boolean {
  return layer.type !== 'shape' && !!layer.field && isHidden(values[layer.field])
}

/** The key an image value is fetched and decoded under: an asset id, or "feed:<item id>". */
export function imageKey(value: FillValue | undefined): string | null {
  if (!value || typeof value !== 'object') return null
  if ('asset_id' in value && value.asset_id) return value.asset_id
  if ('feed_item_id' in value && value.feed_item_id) return `${FEED_PREFIX}${value.feed_item_id}`
  return null
}

/** The RSS item id in an image key, or null for a Library asset. */
export function feedItemIdOf(key: string): string | null {
  return key.startsWith(FEED_PREFIX) ? key.slice(FEED_PREFIX.length) : null
}

/**
 * Values limited to the template's fields, text cut to each field's length and
 * images kept only as asset or RSS item ids. The server applies the same rules.
 */
export function normalizeValues(definition: Pick<StudioDefinition, 'fields'>, raw: FillValues): FillValues {
  const values: FillValues = {}
  for (const field of definition.fields) {
    const value = raw[field.key]
    if (value === undefined || value === null) continue
    if (isHidden(value)) {
      values[field.key] = { hidden: true }
    } else if (field.kind === 'image') {
      if (typeof value !== 'object') continue
      if ('asset_id' in value && UUID.test(value.asset_id)) values[field.key] = { asset_id: value.asset_id }
      else if ('feed_item_id' in value && UUID.test(value.feed_item_id)) values[field.key] = { feed_item_id: value.feed_item_id }
    } else if (typeof value === 'string') {
      values[field.key] = Array.from(value).slice(0, field.max_chars ?? MAX_TEXT).join('')
    }
  }
  return values
}

/** The words a text layer shows: the person's value, or the template's text. */
export function textFor(layer: TextLayer, values: FillValues): string {
  const value = layer.field ? values[layer.field] : undefined
  if (isHidden(value)) return ''
  return typeof value === 'string' ? value : layer.text
}

/**
 * The image an image layer shows, as an image key (see imageKey), or null for
 * an empty placeholder: the person's pick or the feed item's picture first,
 * then the brand logo for a logo slot, then the template's own picture.
 */
export function imageFor(layer: ImageLayer, values: FillValues, theme: Pick<StudioTheme, 'logoAssetId'>): string | null {
  const value = layer.field ? values[layer.field] : undefined
  if (isHidden(value)) return null
  const picked = imageKey(value)
  if (picked) return picked
  if (layer.brand === 'logo' && theme.logoAssetId) return theme.logoAssetId
  return layer.asset_id ?? null
}

/** The post text that goes with the image. */
export function captionFor(definition: Pick<StudioDefinition, 'caption'>, values: FillValues): string {
  const value = values.caption
  if (typeof value === 'string') return value
  return definition.caption?.text ?? ''
}

/** Every image the drawing needs, as image keys, without repeats. */
export function imagesNeeded(definition: StudioDefinition, values: FillValues, theme: Pick<StudioTheme, 'logoAssetId'>): string[] {
  const ids = new Set<string>()
  for (const layer of definition.layers) {
    if (layer.type !== 'image' || layerHidden(layer, values)) continue
    const id = imageFor(layer, values, theme)
    if (id) ids.add(id)
  }
  return [...ids]
}

/** Text fields whose value runs past the field's limit. */
export function overLimit(fields: StudioField[], values: FillValues): string[] {
  return fields
    .filter((f) => f.kind !== 'image' && f.max_chars)
    .filter((f) => {
      const value = values[f.key]
      return typeof value === 'string' && Array.from(value).length > (f.max_chars ?? MAX_TEXT)
    })
    .map((f) => f.key)
}
