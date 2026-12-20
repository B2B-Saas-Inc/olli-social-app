import type { Box } from './draw.ts'
import type {
  ImageLayer, StudioBackground, StudioCanvas, StudioDefinition, StudioField, StudioLayer, TextLayer,
} from './types.ts'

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

// ── Building a design by hand ──
//
// Limits here mirror Studio::TemplateSchema on the server, which re-cleans
// whatever is saved: 40 layers, ids like /^[a-z0-9][a-z0-9_-]{0,39}$/ that are
// unique, a canvas of 200 to 4000 px and 2 or 3 colours in a gradient.

export const MAX_LAYERS = 40
export const MIN_CANVAS = 200
export const MAX_CANVAS = 4000
export const MIN_LAYER_SIZE = 8
/** How close, in canvas pixels, an edge has to come to a guide to snap to it. */
export const SNAP_THRESHOLD = 8
/** How far a copy sits from the layer it was made from. */
export const DUPLICATE_OFFSET = 24

export type NewLayerKind = 'text' | 'image' | 'rect' | 'ellipse' | 'line'

const KIND_NAMES: Record<NewLayerKind, string> = {
  text: 'Text', image: 'Image', rect: 'Box', ellipse: 'Circle', line: 'Line',
}
const KIND_IDS: Record<NewLayerKind, string> = {
  text: 'text', image: 'image', rect: 'box', ellipse: 'circle', line: 'line',
}

/** The name a layer shows in the list: its own, else what it is. */
export function layerTitle(layer: StudioLayer): string {
  if (layer.name) return layer.name
  if (layer.type === 'text') return layer.text.slice(0, 40) || 'Text'
  if (layer.type === 'image') return layer.brand === 'logo' ? 'Logo' : 'Image'
  return layer.shape === 'ellipse' ? 'Circle' : layer.shape === 'line' ? 'Line' : 'Box'
}

/** "Text", or "Text 2", "Text 3" once the earlier names are taken. */
function freeName(base: string, layers: StudioLayer[]): string {
  const taken = new Set(layers.map((l) => l.name))
  if (!taken.has(base)) return base
  let n = 2
  while (taken.has(`${base} ${n}`)) n++
  return `${base} ${n}`
}

function freeId(base: string, layers: StudioLayer[]): string {
  const taken = new Set(layers.map((l) => l.id))
  const stem = base.replace(/-\d+$/, '').slice(0, 32) || 'layer'
  let id = stem
  let n = 1
  while (taken.has(id)) id = `${stem}-${++n}`
  return id
}

/**
 * Adds a new layer in the middle of the canvas, on top. Returns the new
 * definition and the new layer's id, or the definition unchanged and a null id
 * when the layer limit is reached.
 */
export function addLayer<T extends StudioDefinition>(definition: T, kind: NewLayerKind): { definition: T; id: string | null } {
  if (definition.layers.length >= MAX_LAYERS) return { definition, id: null }
  const { width: cw, height: ch } = definition.canvas
  const side = Math.round(Math.min(cw, ch) * 0.4)
  const id = freeId(KIND_IDS[kind], definition.layers)
  const name = freeName(KIND_NAMES[kind], definition.layers)
  const base = { id, name, rotation: 0, opacity: 1 }
  // In the middle, stepped down and right past any layer already sitting at
  // the same spot, so a second new layer never hides exactly behind or over the first.
  const step = Math.max(8, Math.round(Math.min(cw, ch) / 27))
  const centred = (width: number, height: number) => {
    let x = Math.round((cw - width) / 2)
    let y = Math.round((ch - height) / 2)
    const taken = (left: number, top: number) => definition.layers.some((l) => Math.abs(l.x - left) < 1 && Math.abs(l.y - top) < 1)
    while (taken(x, y) && x + step + width <= cw && y + step + height <= ch) {
      x += step
      y += step
    }
    return { x, y, width, height }
  }

  let layer: StudioLayer
  if (kind === 'text') {
    const size = Math.max(6, Math.round(cw / 15))
    layer = {
      ...base, ...centred(Math.round(cw * 0.6), Math.ceil(size * 1.2 * 2)),
      type: 'text', text: 'Your text',
      style: {
        font: 'body', size, min_size: Math.max(6, Math.round(size / 2)), weight: 600, italic: false,
        color: 'palette.text', align: 'left', vertical_align: 'top', line_height: 1.2, letter_spacing: 0,
        transform: 'none', max_lines: 0,
      },
    }
  } else if (kind === 'image') {
    layer = { ...base, ...centred(side, side), type: 'image', fit: 'cover', radius: 0 }
  } else if (kind === 'line') {
    layer = {
      ...base, ...centred(Math.round(cw * 0.4), 8), type: 'shape', shape: 'line', fill: 'palette.primary', radius: 0,
    }
  } else {
    layer = { ...base, ...centred(side, side), type: 'shape', shape: kind, fill: 'palette.primary', radius: 0 }
  }
  return { definition: { ...definition, layers: [...definition.layers, layer] }, id }
}

/**
 * A copy just above the layer, 24 px down and right. The copy never takes the
 * original's fill-in field, so two layers do not share one answer. A feed
 * binding is design, so it is copied.
 */
export function duplicateLayer<T extends StudioDefinition>(definition: T, id: string): { definition: T; id: string | null } {
  const index = definition.layers.findIndex((l) => l.id === id)
  const original = definition.layers[index]
  if (!original || definition.layers.length >= MAX_LAYERS) return { definition, id: null }

  const copyId = freeId(original.id, definition.layers)
  const name = `${layerTitle(original)} copy`.slice(0, 60)
  const shifted = {
    x: clamp(original.x + DUPLICATE_OFFSET, -definition.canvas.width, definition.canvas.width * 2),
    y: clamp(original.y + DUPLICATE_OFFSET, -definition.canvas.height, definition.canvas.height * 2),
  }
  let copy: StudioLayer
  if (original.type === 'shape') {
    copy = { ...original, ...shifted, id: copyId, name }
  } else {
    const { field: _field, ...rest } = original
    copy = { ...rest, ...shifted, id: copyId, name } as TextLayer | ImageLayer
  }
  const layers = [...definition.layers]
  layers.splice(index + 1, 0, copy)
  return { definition: { ...definition, layers }, id: copyId }
}

/** Sets a layer's box in whole pixels. */
export function setLayerBox<T extends StudioDefinition>(definition: T, id: string, box: Box): T {
  return updateLayer(definition, id, (layer) => ({
    ...layer, x: Math.round(box.x), y: Math.round(box.y), width: Math.round(box.width), height: Math.round(box.height),
  }))
}

/** Moves a layer to a place in the stack: 0 is the back, the last is the front. */
export function reorderLayer<T extends StudioDefinition>(definition: T, id: string, toIndex: number): T {
  const from = definition.layers.findIndex((l) => l.id === id)
  const to = clamp(Math.round(toIndex), 0, definition.layers.length - 1)
  if (from < 0 || from === to) return definition
  const layers = [...definition.layers]
  const [layer] = layers.splice(from, 1)
  if (layer) layers.splice(to, 0, layer)
  return { ...definition, layers }
}

/** Changes the canvas's size or background. Layers stay where they are. */
export function setCanvas<T extends StudioDefinition>(
  definition: T, patch: Partial<Pick<StudioCanvas, 'width' | 'height' | 'background'>>,
): T {
  const width = patch.width === undefined ? definition.canvas.width : clamp(Math.round(patch.width), MIN_CANVAS, MAX_CANVAS)
  const height = patch.height === undefined ? definition.canvas.height : clamp(Math.round(patch.height), MIN_CANVAS, MAX_CANVAS)
  const canvas: StudioCanvas = { ...definition.canvas, width, height }
  if (patch.background) canvas.background = cleanBackground(patch.background)
  // A safe area has to leave room inside the canvas.
  const area = canvas.safe_area
  if (area) {
    const half = (length: number) => Math.max(0, Math.floor(length / 2) - 1)
    canvas.safe_area = {
      top: Math.min(area.top, half(height)), bottom: Math.min(area.bottom, half(height)),
      left: Math.min(area.left, half(width)), right: Math.min(area.right, half(width)),
    }
  }
  return { ...definition, canvas }
}

/** A gradient has 2 or 3 colours and an angle of 0 to 360; fewer colours make it solid. */
function cleanBackground(background: StudioBackground): StudioBackground {
  if (background.type === 'gradient') {
    const colors = background.colors.slice(0, 3)
    if (colors.length >= 2) return { type: 'gradient', colors, angle: clamp(Math.round(background.angle), 0, 360) }
    return { type: 'solid', color: colors[0] ?? 'palette.background' }
  }
  return background
}

// ── Resizing ──

export type Handle = 'n' | 's' | 'e' | 'w' | 'ne' | 'nw' | 'se' | 'sw'
export const HANDLES: readonly Handle[] = ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w']

export interface ResizeOptions {
  /** Keeps the box's shape, as the Shift key does. */
  lockAspect?: boolean
  /** The smallest a side may be. Defaults to 8. */
  min?: number
  /** The largest a side may be. Defaults to no limit. */
  max?: number
}

/**
 * The box after dragging one of its handles by dx, dy canvas pixels from where
 * the drag began. The opposite edge (or corner) stays put. Sides are whole
 * pixels, at least `min`. Rotation is ignored: the box is measured as if the
 * layer were not turned, which is also how the handles are drawn.
 */
export function resizeBox(box: Box, handle: Handle, dx: number, dy: number, options: ResizeOptions = {}): Box {
  const min = options.min ?? MIN_LAYER_SIZE
  const max = options.max ?? Infinity
  const left = handle.includes('w')
  const right = handle.includes('e')
  const top = handle.includes('n')
  const bottom = handle.includes('s')
  const sideways = left || right
  const vertical = top || bottom

  let width = box.width
  let height = box.height
  if (sideways) width = clamp(Math.round(box.width + (left ? -dx : dx)), min, max)
  if (vertical) height = clamp(Math.round(box.height + (top ? -dy : dy)), min, max)

  if (options.lockAspect && box.width > 0 && box.height > 0) {
    // Scale by whichever side moved more, then keep both sides inside the limits.
    const sw = width / box.width
    const sh = height / box.height
    let scale = sideways && vertical ? (Math.abs(sw - 1) >= Math.abs(sh - 1) ? sw : sh) : sideways ? sw : sh
    scale = Math.max(scale, min / box.width, min / box.height)
    scale = Math.min(scale, max / box.width, max / box.height)
    width = Math.max(1, Math.round(box.width * scale))
    height = Math.max(1, Math.round(box.height * scale))
  }

  const rightEdge = box.x + box.width
  const bottomEdge = box.y + box.height
  // Anchored on the opposite side; a handle that does not move an axis centres on it.
  const x = left ? rightEdge - width : right ? box.x : box.x + Math.round((box.width - width) / 2)
  const y = top ? bottomEdge - height : bottom ? box.y : box.y + Math.round((box.height - height) / 2)
  return { x, y, width, height }
}

/** Resizes a layer by dragging a handle dx, dy from where the layer is now. See resizeBox. */
export function resizeLayer<T extends StudioDefinition>(
  definition: T, id: string, handle: Handle, dx: number, dy: number, options: ResizeOptions = {},
): T {
  const layer = definition.layers.find((l) => l.id === id)
  if (!layer) return definition
  const max = options.max ?? Math.max(definition.canvas.width, definition.canvas.height) * 2
  return setLayerBox(definition, id, resizeBox(layer, handle, dx, dy, { ...options, max }))
}

// ── Snapping ──

export interface Guide {
  axis: 'x' | 'y'
  /** Where the line sits on the canvas, in canvas pixels. */
  position: number
}

/**
 * Pulls a box onto the canvas's edges, its centre and its safe area when it
 * comes within `threshold` canvas pixels. Moving ('move') snaps the box's left,
 * centre and right (and top, middle and bottom) and shifts the whole box;
 * resizing snaps only the edges the handle is moving. Returns the box and the
 * lines to draw.
 */
export function snap(
  box: Box, canvas: Pick<StudioCanvas, 'width' | 'height' | 'safe_area'>, mode: 'move' | Handle,
  threshold: number = SNAP_THRESHOLD,
): { box: Box; guides: Guide[] } {
  const moving = mode === 'move'
  const xs = axisTargets(canvas.width, canvas.safe_area?.left, canvas.safe_area?.right)
  const ys = axisTargets(canvas.height, canvas.safe_area?.top, canvas.safe_area?.bottom)
  const guides: Guide[] = []
  let { x, y, width, height } = box

  const hx = nearest(
    moving ? [x, x + width / 2, x + width] : [mode.includes('w') ? x : null, mode.includes('e') ? x + width : null],
    xs, threshold,
  )
  if (hx) {
    if (moving) x += hx.shift
    else if (mode.includes('w')) { x += hx.shift; width -= hx.shift }
    else width += hx.shift
    guides.push({ axis: 'x', position: hx.target })
  }
  const hy = nearest(
    moving ? [y, y + height / 2, y + height] : [mode.includes('n') ? y : null, mode.includes('s') ? y + height : null],
    ys, threshold,
  )
  if (hy) {
    if (moving) y += hy.shift
    else if (mode.includes('n')) { y += hy.shift; height -= hy.shift }
    else height += hy.shift
    guides.push({ axis: 'y', position: hy.target })
  }
  if (!moving && (width < 1 || height < 1)) return { box, guides: [] }
  return { box: { x: Math.round(x), y: Math.round(y), width: Math.round(width), height: Math.round(height) }, guides }
}

function axisTargets(length: number, before = 0, after = 0): number[] {
  const targets = [0, length / 2, length]
  if (before > 0) targets.push(before)
  if (after > 0) targets.push(length - after)
  return [...new Set(targets)]
}

function nearest(lines: (number | null)[], targets: number[], threshold: number): { shift: number; target: number } | null {
  let best: { shift: number; target: number } | null = null
  for (const line of lines) {
    if (line === null) continue
    for (const target of targets) {
      const shift = target - line
      if (Math.abs(shift) <= threshold && (!best || Math.abs(shift) < Math.abs(best.shift))) best = { shift, target }
    }
  }
  return best
}

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value))
}
