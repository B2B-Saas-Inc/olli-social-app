// A template in the four common post shapes. The main design is the one the
// template was made in; each other standard shape has its own canvas and
// layers, so it can be laid out on its own. Fields, palette, fonts and the
// post text are shared, so one fill-in makes every size.
//
// A shape with no stored layout is adapted from the main design each time it
// is drawn, so it follows the main design until the template is saved; saving
// stores every shape, and from then on each changes only when it is edited.
// The server keeps the same shape list (Studio::TemplateSchema::SIZE_SHAPES).
import type { SafeArea, StudioCanvas, StudioDefinition, StudioLayer, StudioSize } from './types.ts'

export const STACK_SIZES = [
  { key: '1:1', label: 'Square', width: 1080, height: 1080 },
  { key: '4:5', label: 'Portrait', width: 1080, height: 1350 },
  { key: '9:16', label: 'Story', width: 1080, height: 1920 },
  { key: '16:9', label: 'Landscape', width: 1920, height: 1080 },
] as const

export type StackSize = (typeof STACK_SIZES)[number]

/** The key the main design goes by when its shape is not one of the four. */
export const MAIN_KEY = 'main'

/** One size of a template, as the editor and the export draw it. */
export interface SizeView {
  key: string
  /** "Square · 1:1", or "Original · 1200 × 628" for a main design of another shape. */
  label: string
  main: boolean
  /** False while the size is adapted from the main design rather than stored. */
  stored: boolean
  definition: StudioDefinition
}

/** The standard shape a canvas has, within 2%, or null. */
export function shapeOf(width: number, height: number): StackSize | null {
  return STACK_SIZES.find((s) => Math.abs((width / height) / (s.width / s.height) - 1) < 0.02) ?? null
}

/** The key the main design goes by: its shape, or "main". */
export function mainKey(definition: Pick<StudioDefinition, 'canvas'>): string {
  return shapeOf(definition.canvas.width, definition.canvas.height)?.key ?? MAIN_KEY
}

/** Every size of the template, main first, then each standard shape it is not. */
export function sizesOf(definition: StudioDefinition): SizeView[] {
  const base = withoutSizes(definition)
  const ownKey = mainKey(definition)
  const ownShape = STACK_SIZES.find((s) => s.key === ownKey)
  const views: SizeView[] = [{
    key: ownKey,
    label: ownShape ? `${ownShape.label} · ${ownShape.key}` : `Original · ${definition.canvas.width} × ${definition.canvas.height}`,
    main: true,
    stored: true,
    definition: base,
  }]
  for (const shape of STACK_SIZES) {
    if (shape.key === ownKey) continue
    const stored = definition.sizes?.find((size) => size.key === shape.key)
    const layout = stored ?? adaptLayout(base, shape)
    views.push({
      key: shape.key,
      label: `${shape.label} · ${shape.key}`,
      main: false,
      stored: !!stored,
      definition: { ...base, canvas: layout.canvas, layers: layout.layers },
    })
  }
  return views
}

/** One size as a definition the editor and drawing code can use; the main design for an unknown key. */
export function viewOf(definition: StudioDefinition, key: string): StudioDefinition {
  return (sizesOf(definition).find((view) => view.key === key) ?? sizesOf(definition)[0]!).definition
}

/**
 * Puts an edited size back. Palette, fonts, caption and fields are shared, so
 * changes to them reach every size; canvas and layers reach only this one.
 * A field is kept while any size still shows it.
 */
export function writeView(definition: StudioDefinition, key: string, view: StudioDefinition): StudioDefinition {
  const shared = { palette: view.palette, fonts: view.fonts, caption: view.caption }
  let next: StudioDefinition
  if (key === mainKey(definition)) {
    next = { ...definition, ...shared, canvas: view.canvas, layers: view.layers }
  } else {
    const size: StudioSize = { key, canvas: view.canvas, layers: view.layers }
    const sizes = definition.sizes ?? []
    next = {
      ...definition,
      ...shared,
      sizes: sizes.some((s) => s.key === key) ? sizes.map((s) => (s.key === key ? size : s)) : [...sizes, size],
    }
  }
  return { ...next, fields: sharedFields(next, [...view.fields, ...definition.fields]) }
}

/** Stores every size, so each is laid out on its own from now on. */
export function withAllSizes(definition: StudioDefinition): StudioDefinition {
  const sizes = sizesOf(definition)
    .filter((view) => !view.main)
    .map((view) => ({ key: view.key, canvas: view.definition.canvas, layers: view.definition.layers }))
  return { ...definition, sizes }
}

/** Lays a size out again from the main design, dropping its own layout. */
export function resetSize(definition: StudioDefinition, key: string): StudioDefinition {
  const sizes = (definition.sizes ?? []).filter((size) => size.key !== key)
  const next = { ...definition, sizes }
  return { ...next, fields: sharedFields(next, definition.fields) }
}

/** The layers of every size, main first: for finding fonts, pictures and bindings. */
export function allLayers(definition: StudioDefinition): StudioLayer[] {
  return sizesOf(definition).flatMap((view) => view.definition.layers)
}

/** The definition with every size's layers, for code that reads layers to find fields, fonts or pictures. */
export function withEveryLayer(definition: StudioDefinition): StudioDefinition {
  return { ...withoutSizes(definition), layers: allLayers(definition) }
}

function withoutSizes(definition: StudioDefinition): StudioDefinition {
  const { sizes: _sizes, ...rest } = definition
  return rest
}

// Fields shown by a layer in some size, or the post text; first-listed wins on a repeated key.
function sharedFields(definition: StudioDefinition, candidates: StudioDefinition['fields']): StudioDefinition['fields'] {
  const shown = new Set(allLayers(definition).flatMap((l) => (l.type !== 'shape' && l.field ? [l.field] : [])))
  if (definition.caption) shown.add('caption')
  const seen = new Set<string>()
  return candidates.filter((field) => {
    if (seen.has(field.key) || !shown.has(field.key)) return false
    seen.add(field.key)
    return true
  })
}

// ── Adapting the main design to another shape ──

type Box = { x: number; y: number; width: number; height: number }

const SPAN = 0.9
const EDGE = 0.15

/**
 * The main design laid out on another canvas. Layers that span the canvas
 * (backgrounds) or its content area (the canvas inside its safe area, such as
 * a text column) stretch with it. Others keep their proportions, scaled by the
 * smaller of the two stretches so text and logos are not distorted, and keep
 * their place (see axis). A 9:16 size keeps clear of the Stories and Reels
 * controls at the top and bottom.
 */
export function adaptLayout(
  main: Pick<StudioDefinition, 'canvas' | 'layers'>, target: { width: number; height: number; key?: string },
): { canvas: StudioCanvas; layers: StudioLayer[] } {
  const from = main.canvas
  const scale = Math.min(target.width / from.width, target.height / from.height)
  const safeArea = adaptSafeArea(from, target, scale)
  const canvas: StudioCanvas = { width: target.width, height: target.height, background: from.background }
  if (safeArea) canvas.safe_area = safeArea

  const fromBox = contentBox(from.width, from.height, from.safe_area)
  const toBox = contentBox(target.width, target.height, safeArea)
  const layers = main.layers.map((layer) => adaptLayer(layer, from, canvas, fromBox, toBox, scale))
  return { canvas, layers }
}

function adaptLayer(layer: StudioLayer, from: StudioCanvas, to: StudioCanvas, fromBox: Box, toBox: Box, scale: number): StudioLayer {
  const [x, width] = axis(layer.x, layer.width, from.width, to.width, fromBox.x, fromBox.width, toBox.x, toBox.width, scale)
  const [y, height] = axis(layer.y, layer.height, from.height, to.height, fromBox.y, fromBox.height, toBox.y, toBox.height, scale)
  const box = { x: round(x), y: round(y), width: Math.max(1, round(width)), height: Math.max(1, round(height)) }

  if (layer.type === 'text') {
    const size = round(layer.style.size * scale, 1)
    return {
      ...layer, ...box,
      style: {
        ...layer.style, size,
        min_size: Math.min(size, round(layer.style.min_size * scale, 1)),
        letter_spacing: round(layer.style.letter_spacing * scale, 1),
      },
    }
  }
  if (layer.type === 'image') return { ...layer, ...box, radius: round(layer.radius * scale) }
  return {
    ...layer, ...box, radius: round(layer.radius * scale),
    ...(layer.stroke && { stroke: { ...layer.stroke, width: Math.max(1, round(layer.stroke.width * scale)) } }),
  }
}

/**
 * One axis of a layer: its new start and length.
 * - Spanning the canvas (a background): stretches with the canvas.
 * - Spanning the content area (a text column): stretches with the content area.
 * - Otherwise its length is scaled and it keeps its place: on the canvas edge
 *   it touched (a full-bleed photo), the same gap from the content edge it was
 *   near (a logo in a corner), or its centre at the same fraction of the content area.
 */
function axis(
  start: number, length: number, fromLength: number, toLength: number,
  fromBoxStart: number, fromBoxLength: number, toBoxStart: number, toBoxLength: number, scale: number,
): [number, number] {
  if (length >= fromLength * SPAN) return [start * (toLength / fromLength), length * (toLength / fromLength)]
  if (length >= fromBoxLength * SPAN) {
    const k = toBoxLength / fromBoxLength
    return [toBoxStart + (start - fromBoxStart) * k, length * k]
  }

  const end = start + length
  const newLength = length * scale
  const touchesStart = start <= 0
  const touchesEnd = end >= fromLength
  const nearStart = start - fromBoxStart <= fromLength * EDGE
  const nearEnd = fromBoxStart + fromBoxLength - end <= fromLength * EDGE
  let next: number
  if (touchesStart && !touchesEnd) next = start * scale
  else if (touchesEnd && !touchesStart) next = toLength - (fromLength - end) * scale - newLength
  else if (nearStart && !nearEnd) next = toBoxStart + (start - fromBoxStart) * scale
  else if (nearEnd && !nearStart) next = toBoxStart + toBoxLength - (fromBoxStart + fromBoxLength - end) * scale - newLength
  else next = toBoxStart + ((start + length / 2 - fromBoxStart) / fromBoxLength) * toBoxLength - newLength / 2
  // A layer that was on the canvas stays on it.
  const inside = start >= 0 && end <= fromLength
  return [inside && newLength <= toLength ? Math.min(Math.max(next, 0), toLength - newLength) : next, newLength]
}

function adaptSafeArea(from: StudioCanvas, to: { width: number; height: number; key?: string }, scale: number): SafeArea | undefined {
  const area = from.safe_area
  const scaled: SafeArea = {
    top: round((area?.top ?? 0) * scale), right: round((area?.right ?? 0) * scale),
    bottom: round((area?.bottom ?? 0) * scale), left: round((area?.left ?? 0) * scale),
  }
  if (shapeOf(to.width, to.height)?.key === '9:16') {
    // Stories and Reels cover about the top 14% and bottom 20% with the app's own controls.
    scaled.top = Math.max(scaled.top, Math.round(to.height * 0.14))
    scaled.bottom = Math.max(scaled.bottom, Math.round(to.height * 0.2))
  }
  const limit = (length: number) => Math.floor(length / 2) - 1
  scaled.top = Math.min(scaled.top, limit(to.height))
  scaled.bottom = Math.min(scaled.bottom, limit(to.height))
  scaled.left = Math.min(scaled.left, limit(to.width))
  scaled.right = Math.min(scaled.right, limit(to.width))
  return Object.values(scaled).every((v) => v === 0) ? undefined : scaled
}

function contentBox(width: number, height: number, area: SafeArea | undefined): Box {
  return {
    x: area?.left ?? 0, y: area?.top ?? 0,
    width: width - (area?.left ?? 0) - (area?.right ?? 0), height: height - (area?.top ?? 0) - (area?.bottom ?? 0),
  }
}

function round(value: number, places = 0): number {
  const factor = 10 ** places
  return Math.round(value * factor) / factor
}
