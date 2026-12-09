import { imageFor, layerHidden, textFor } from './fill.ts'
import { applyTransform, cssFont, resolveColor, resolveFont } from './style.ts'
import type { StudioTheme } from './style.ts'
import { layoutText } from './textLayout.ts'
import type {
  FillValues, ImageLayer, SafeArea, ShapeLayer, StudioBackground, StudioCanvas, StudioDefinition, TextLayer,
} from './types.ts'

/** A decoded picture the canvas can draw, with its natural size. */
export interface LoadedImage {
  source: CanvasImageSource
  width: number
  height: number
}

export interface DrawOptions {
  definition: StudioDefinition
  values: FillValues
  theme: StudioTheme
  images: ReadonlyMap<string, LoadedImage>
  /** Draw empty image slots as labelled boxes: on screen yes, in the export no. */
  placeholders?: boolean
  /** Outline the safe area: in the design editor only. */
  guides?: boolean
}

export interface Box {
  x: number
  y: number
  width: number
  height: number
}

export interface DrawReport {
  /** Text layers whose words did not fit even at the smallest size. */
  truncated: string[]
}

/**
 * Draws a template at its full size into a 2D context. The same function makes
 * the on-screen preview and the exported PNG, so what people see is what they get.
 */
export function drawTemplate(ctx: CanvasRenderingContext2D, options: DrawOptions): DrawReport {
  const { definition, theme } = options
  const { width, height } = definition.canvas
  const report: DrawReport = { truncated: [] }

  ctx.save()
  ctx.clearRect(0, 0, width, height)
  paintBackground(ctx, definition.canvas.background, width, height, theme)

  for (const layer of definition.layers) {
    if (layerHidden(layer, options.values)) continue
    ctx.save()
    ctx.globalAlpha = layer.opacity
    if (layer.rotation) {
      const cx = layer.x + layer.width / 2
      const cy = layer.y + layer.height / 2
      ctx.translate(cx, cy)
      ctx.rotate((layer.rotation * Math.PI) / 180)
      ctx.translate(-cx, -cy)
    }
    if (layer.type === 'shape') drawShape(ctx, layer, theme)
    if (layer.type === 'image') drawImageLayer(ctx, layer, options)
    if (layer.type === 'text' && drawText(ctx, layer, options)) report.truncated.push(layer.id)
    ctx.restore()
  }

  if (options.guides && definition.canvas.safe_area) drawSafeArea(ctx, definition.canvas)
  ctx.restore()
  return report
}

/** The rectangle inside a canvas's safe area. */
export function safeRect(canvas: Pick<StudioCanvas, 'width' | 'height' | 'safe_area'>): Box {
  const area: SafeArea = canvas.safe_area ?? { top: 0, right: 0, bottom: 0, left: 0 }
  return {
    x: area.left,
    y: area.top,
    width: Math.max(0, canvas.width - area.left - area.right),
    height: Math.max(0, canvas.height - area.top - area.bottom),
  }
}

/**
 * Where a text or image layer's content goes: its own box, trimmed to the
 * canvas's safe area unless the layer opts out. Empty when the layer lies
 * wholly outside it.
 */
export function contentBox(
  layer: Box & { type: string; ignore_safe_area?: boolean },
  canvas: Pick<StudioCanvas, 'width' | 'height' | 'safe_area'>,
): Box {
  const own = { x: layer.x, y: layer.y, width: layer.width, height: layer.height }
  if (!canvas.safe_area || layer.ignore_safe_area || layer.type === 'shape') return own
  const safe = safeRect(canvas)
  const x = Math.max(own.x, safe.x)
  const y = Math.max(own.y, safe.y)
  const right = Math.min(own.x + own.width, safe.x + safe.width)
  const bottom = Math.min(own.y + own.height, safe.y + safe.height)
  return { x, y, width: Math.max(0, right - x), height: Math.max(0, bottom - y) }
}

function drawSafeArea(ctx: CanvasRenderingContext2D, canvas: StudioCanvas): void {
  const { x, y, width, height } = safeRect(canvas)
  const line = Math.max(2, canvas.width / 400)
  ctx.save()
  ctx.globalAlpha = 1
  ctx.strokeStyle = 'rgba(219, 39, 119, 0.85)'
  ctx.lineWidth = line
  ctx.setLineDash([line * 6, line * 4])
  ctx.strokeRect(x, y, width, height)
  ctx.restore()
}

function paintBackground(
  ctx: CanvasRenderingContext2D, background: StudioBackground, width: number, height: number, theme: StudioTheme,
): void {
  if (background.type === 'gradient') {
    const colors = background.colors.map((c) => resolveColor(c, theme.palette)).filter((c): c is string => !!c)
    if (colors.length >= 2) {
      const [x0, y0, x1, y1] = gradientLine(background.angle, width, height)
      const gradient = ctx.createLinearGradient(x0, y0, x1, y1)
      colors.forEach((color, i) => gradient.addColorStop(i / (colors.length - 1), color))
      ctx.fillStyle = gradient
      ctx.fillRect(0, 0, width, height)
      return
    }
  }
  const solid = background.type === 'solid' ? background.color : undefined
  ctx.fillStyle = resolveColor(solid, theme.palette) ?? theme.palette.background
  ctx.fillRect(0, 0, width, height)
}

/** The start and end of a CSS linear-gradient line: 0° points up, 90° right. */
export function gradientLine(angle: number, width: number, height: number): [number, number, number, number] {
  const radians = (angle * Math.PI) / 180
  const dx = Math.sin(radians)
  const dy = -Math.cos(radians)
  const half = (Math.abs(width * dx) + Math.abs(height * dy)) / 2
  const cx = width / 2
  const cy = height / 2
  return [cx - dx * half, cy - dy * half, cx + dx * half, cy + dy * half]
}

function drawShape(ctx: CanvasRenderingContext2D, layer: ShapeLayer, theme: StudioTheme): void {
  const fill = resolveColor(layer.fill, theme.palette)
  const stroke = layer.stroke ? resolveColor(layer.stroke.color, theme.palette) : null
  const { x, y, width, height } = layer

  if (layer.shape === 'line') {
    const horizontal = width >= height
    ctx.beginPath()
    if (horizontal) {
      ctx.moveTo(x, y + height / 2)
      ctx.lineTo(x + width, y + height / 2)
    } else {
      ctx.moveTo(x + width / 2, y)
      ctx.lineTo(x + width / 2, y + height)
    }
    ctx.strokeStyle = stroke ?? fill ?? theme.palette.text
    ctx.lineWidth = layer.stroke?.width ?? Math.max(1, Math.min(width, height))
    ctx.stroke()
    return
  }

  ctx.beginPath()
  if (layer.shape === 'ellipse') {
    ctx.ellipse(x + width / 2, y + height / 2, width / 2, height / 2, 0, 0, Math.PI * 2)
  } else {
    roundedRect(ctx, x, y, width, height, layer.radius)
  }
  if (fill) {
    ctx.fillStyle = fill
    ctx.fill()
  }
  if (stroke && layer.stroke && layer.stroke.width > 0) {
    ctx.strokeStyle = stroke
    ctx.lineWidth = layer.stroke.width
    ctx.stroke()
  }
}

function drawImageLayer(ctx: CanvasRenderingContext2D, layer: ImageLayer, options: DrawOptions): void {
  const id = imageFor(layer, options.values, options.theme)
  const image = id ? options.images.get(id) : undefined
  const { x, y, width, height } = contentBox(layer, options.definition.canvas)
  if (width <= 0 || height <= 0) return

  ctx.save()
  ctx.beginPath()
  roundedRect(ctx, x, y, width, height, layer.radius)
  ctx.clip()

  if (image && image.width > 0 && image.height > 0) {
    const [sx, sy, sw, sh, dx, dy, dw, dh] = fitImage(layer.fit, image.width, image.height, x, y, width, height, layer.focus)
    ctx.drawImage(image.source, sx, sy, sw, sh, dx, dy, dw, dh)
  } else if (options.placeholders) {
    // Light enough to read on any design; never part of an export.
    ctx.fillStyle = 'rgba(241, 245, 249, 0.8)'
    ctx.fillRect(x, y, width, height)
    ctx.strokeStyle = 'rgba(100, 116, 139, 0.7)'
    ctx.lineWidth = Math.max(2, Math.min(width, height) / 120)
    ctx.setLineDash([ctx.lineWidth * 4, ctx.lineWidth * 3])
    ctx.strokeRect(x, y, width, height)
    ctx.setLineDash([])
    const label = layer.placeholder ?? (layer.brand === 'logo' ? 'Logo' : 'Image')
    const size = Math.max(16, Math.min(height * 0.3, width * 0.12))
    ctx.fillStyle = 'rgba(71, 85, 105, 0.9)'
    ctx.font = `500 ${Math.round(size)}px "Inter", sans-serif`
    ctx.textAlign = 'center'
    ctx.textBaseline = 'middle'
    ctx.fillText(label, x + width / 2, y + height / 2, width * 0.9)
  }
  ctx.restore()
}

/**
 * drawImage's source and destination rectangles for cover or contain. The
 * focal point (0 to 1 each way, centre by default) is the part of the picture
 * kept in view when cover crops it, and where contain places it in the box.
 */
export function fitImage(
  fit: ImageLayer['fit'], imageWidth: number, imageHeight: number,
  x: number, y: number, width: number, height: number,
  focus: { x: number; y: number } = { x: 0.5, y: 0.5 },
): [number, number, number, number, number, number, number, number] {
  const fx = clamp01(focus.x)
  const fy = clamp01(focus.y)
  if (fit === 'contain') {
    const scale = Math.min(width / imageWidth, height / imageHeight)
    const dw = imageWidth * scale
    const dh = imageHeight * scale
    return [0, 0, imageWidth, imageHeight, x + (width - dw) * fx, y + (height - dh) * fy, dw, dh]
  }
  const scale = Math.max(width / imageWidth, height / imageHeight)
  const sw = width / scale
  const sh = height / scale
  // Centre the crop on the focal point, then keep it inside the picture.
  const sx = Math.min(imageWidth - sw, Math.max(0, imageWidth * fx - sw / 2))
  const sy = Math.min(imageHeight - sh, Math.max(0, imageHeight * fy - sh / 2))
  return [sx, sy, sw, sh, x, y, width, height]
}

function clamp01(n: number): number {
  return Number.isFinite(n) ? Math.min(1, Math.max(0, n)) : 0.5
}

// Returns true when the text had to be cut.
function drawText(ctx: CanvasRenderingContext2D, layer: TextLayer, options: DrawOptions): boolean {
  const { style } = layer
  const { palette, fonts } = options.theme
  const family = resolveFont(style.font, fonts)
  const text = applyTransform(textFor(layer, options.values), style.transform)

  const background = resolveColor(style.background, palette)
  if (background) {
    ctx.fillStyle = background
    ctx.fillRect(layer.x, layer.y, layer.width, layer.height)
  }
  if (!text.trim()) return false
  // The words stay inside the safe area; a highlight behind them keeps its designed size.
  const { x, y, width, height } = contentBox(layer, options.definition.canvas)
  if (width <= 0 || height <= 0) return true

  setLetterSpacing(ctx, 0)
  const layout = layoutText({
    text, style, width, height,
    measure: (t, size) => {
      ctx.font = cssFont(style, size, family)
      return ctx.measureText(t).width
    },
  })

  ctx.font = cssFont(style, layout.size, family)
  ctx.fillStyle = resolveColor(style.color, palette) ?? palette.text
  ctx.textBaseline = 'middle'
  ctx.textAlign = style.align
  const spaced = setLetterSpacing(ctx, layout.letterSpacing)

  const total = layout.lines.length * layout.lineHeight
  const top = style.vertical_align === 'top' ? y
    : style.vertical_align === 'bottom' ? y + height - total
      : y + (height - total) / 2
  // Canvas letter spacing also trails the last letter; shift to keep centred and right text in place.
  const trail = spaced ? layout.letterSpacing : 0
  const anchor = style.align === 'left' ? x
    : style.align === 'right' ? x + width + trail
      : x + width / 2 + trail / 2

  layout.lines.forEach((line, i) => {
    ctx.fillText(line, anchor, top + layout.lineHeight * (i + 0.5))
  })
  setLetterSpacing(ctx, 0)
  return layout.truncated
}

// letterSpacing on a 2D context is recent; without it text is drawn unspaced.
function setLetterSpacing(ctx: CanvasRenderingContext2D, px: number): boolean {
  if (!('letterSpacing' in ctx)) return false
  ;(ctx as CanvasRenderingContext2D & { letterSpacing: string }).letterSpacing = `${px}px`
  return px !== 0
}

function roundedRect(ctx: CanvasRenderingContext2D, x: number, y: number, width: number, height: number, radius: number): void {
  const r = Math.max(0, Math.min(radius, width / 2, height / 2))
  if (r === 0) {
    ctx.rect(x, y, width, height)
    return
  }
  ctx.moveTo(x + r, y)
  ctx.arcTo(x + width, y, x + width, y + height, r)
  ctx.arcTo(x + width, y + height, x, y + height, r)
  ctx.arcTo(x, y + height, x, y, r)
  ctx.arcTo(x, y, x + width, y, r)
  ctx.closePath()
}
