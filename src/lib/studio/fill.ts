import type { StudioTheme } from './style.ts'
import type { FillValues, ImageLayer, StudioDefinition, StudioField, TextLayer } from './types.ts'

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

/**
 * Values limited to the template's fields, text cut to each field's length and
 * images kept only as asset ids. The server applies the same rules.
 */
export function normalizeValues(definition: Pick<StudioDefinition, 'fields'>, raw: FillValues): FillValues {
  const values: FillValues = {}
  for (const field of definition.fields) {
    const value = raw[field.key]
    if (value === undefined || value === null) continue
    if (field.kind === 'image') {
      if (typeof value === 'object' && UUID.test(value.asset_id)) values[field.key] = { asset_id: value.asset_id }
    } else if (typeof value === 'string') {
      values[field.key] = Array.from(value).slice(0, field.max_chars ?? MAX_TEXT).join('')
    }
  }
  return values
}

/** The words a text layer shows: the person's value, or the template's text. */
export function textFor(layer: TextLayer, values: FillValues): string {
  const value = layer.field ? values[layer.field] : undefined
  return typeof value === 'string' ? value : layer.text
}

/**
 * The Library image an image layer shows, or null for an empty placeholder:
 * the person's pick first, then the brand logo for a logo slot, then the
 * template's own picture.
 */
export function imageFor(layer: ImageLayer, values: FillValues, theme: Pick<StudioTheme, 'logoAssetId'>): string | null {
  const value = layer.field ? values[layer.field] : undefined
  if (value && typeof value === 'object' && value.asset_id) return value.asset_id
  if (layer.brand === 'logo' && theme.logoAssetId) return theme.logoAssetId
  return layer.asset_id ?? null
}

/** The post text that goes with the image. */
export function captionFor(definition: Pick<StudioDefinition, 'caption'>, values: FillValues): string {
  const value = values.caption
  if (typeof value === 'string') return value
  return definition.caption?.text ?? ''
}

/** Every Library image the drawing needs, without repeats. */
export function imagesNeeded(definition: StudioDefinition, values: FillValues, theme: Pick<StudioTheme, 'logoAssetId'>): string[] {
  const ids = new Set<string>()
  for (const layer of definition.layers) {
    if (layer.type !== 'image') continue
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
