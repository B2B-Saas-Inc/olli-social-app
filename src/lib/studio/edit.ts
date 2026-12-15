import type { StudioDefinition, StudioField, StudioLayer } from './types.ts'

/** The topmost layer under a point on the canvas, ignoring rotation. */
export function layerAt(definition: Pick<StudioDefinition, 'layers'>, x: number, y: number): StudioLayer | null {
  for (let i = definition.layers.length - 1; i >= 0; i--) {
    const layer = definition.layers[i]
    if (!layer) continue
    if (x >= layer.x && x <= layer.x + layer.width && y >= layer.y && y <= layer.y + layer.height) return layer
  }
  return null
}

/** A copy of the definition with one layer changed. */
export function updateLayer<T extends StudioDefinition>(
  definition: T, id: string, change: (layer: StudioLayer) => StudioLayer,
): T {
  return { ...definition, layers: definition.layers.map((layer) => (layer.id === id ? change(layer) : layer)) }
}

/** Moves a layer by whole pixels. */
export function moveLayer<T extends StudioDefinition>(definition: T, id: string, dx: number, dy: number): T {
  return updateLayer(definition, id, (layer) => ({ ...layer, x: Math.round(layer.x + dx), y: Math.round(layer.y + dy) }))
}

/** Moves a layer up (toward the front) or down the stack by one. */
export function restack<T extends StudioDefinition>(definition: T, id: string, direction: 1 | -1): T {
  const layers = [...definition.layers]
  const index = layers.findIndex((l) => l.id === id)
  const target = index + direction
  if (index < 0 || target < 0 || target >= layers.length) return definition
  const [layer] = layers.splice(index, 1)
  if (layer) layers.splice(target, 0, layer)
  return { ...definition, layers }
}

export function removeLayer<T extends StudioDefinition>(definition: T, id: string): T {
  const layer = definition.layers.find((l) => l.id === id)
  const layers = definition.layers.filter((l) => l.id !== id)
  const field = layer && layer.type !== 'shape' ? layer.field : undefined
  const stillShown = field && layers.some((l) => l.type !== 'shape' && l.field === field)
  return {
    ...definition,
    layers,
    fields: field && !stillShown ? definition.fields.filter((f) => f.key !== field) : definition.fields,
  }
}

/**
 * Makes a text or image layer something to fill in, or fixed design. A new
 * field takes the layer's name as its label; the server fills in the rest.
 */
export function setLayerEditable<T extends StudioDefinition>(definition: T, id: string, editable: boolean): T {
  const layer = definition.layers.find((l) => l.id === id)
  if (!layer || layer.type === 'shape') return definition

  if (!editable) {
    const field = layer.field
    const next = updateLayer(definition, id, (l) => ({ ...l, field: undefined }) as StudioLayer)
    const stillShown = next.layers.some((l) => l.type !== 'shape' && l.field === field)
    return stillShown ? next : { ...next, fields: next.fields.filter((f) => f.key !== field) }
  }
  if (layer.field) return definition

  const key = uniqueKey(layer.name ?? layer.id, definition.fields)
  const field: StudioField = layer.type === 'image'
    ? { key, label: layer.name ?? 'Image', kind: 'image' }
    : { key, label: layer.name ?? 'Text', kind: 'text', max_chars: Math.max(40, layer.text.length * 2) }
  const next = updateLayer(definition, id, (l) => ({ ...l, field: key }) as StudioLayer)
  return { ...next, fields: [...next.fields, field] }
}

function uniqueKey(name: string, fields: StudioField[]): string {
  let base = name.toLowerCase().replace(/[^a-z0-9_]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 32) || 'field'
  if (base === 'caption') base = 'caption_text'
  let key = base
  let n = 1
  while (fields.some((f) => f.key === key)) key = `${base}_${++n}`
  return key
}

/** The part of the screenshot the template was read from, in image pixels. */
export function sourceCrop(
  box: [number, number, number, number] | null, imageWidth: number, imageHeight: number,
): [number, number, number, number] {
  const [x0, y0, x1, y1] = box ?? [0, 0, 1, 1]
  return [x0 * imageWidth, y0 * imageHeight, (x1 - x0) * imageWidth, (y1 - y0) * imageHeight]
}
