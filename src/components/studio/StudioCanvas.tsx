import { useEffect, useId, useRef, useState } from 'react'
import { drawTemplate } from '@/lib/studio/draw'
import type { Box, DrawReport, LoadedImage } from '@/lib/studio/draw'
import { HANDLES, layerAt, resizeBox, snap, SNAP_THRESHOLD, sourceCrop } from '@/lib/studio/edit'
import type { Guide, Handle } from '@/lib/studio/edit'
import type { StudioTheme } from '@/lib/studio/style'
import type { FillValues, StudioDefinition } from '@/lib/studio/types'
import { cn } from '@/lib/utils'

interface StudioCanvasProps {
  definition: StudioDefinition
  values: FillValues
  theme: StudioTheme
  images: ReadonlyMap<string, LoadedImage>
  /** Changes when fonts finish loading, so text is drawn again in them. */
  fontsVersion: number
  /** The screenshot, laid over the design to compare against. */
  source?: { image: LoadedImage; box: [number, number, number, number] | null; opacity: number }
  selectedLayerId?: string | null
  onSelectLayer?: (id: string | null) => void
  onMoveLayer?: (id: string, dx: number, dy: number) => void
  /** A handle was dragged: the layer's new box, in canvas pixels. */
  onResizeLayer?: (id: string, box: Box) => void
  /** An arrow key: a nudge of dx, dy pixels. Falls back to onMoveLayer. */
  onNudgeLayer?: (id: string, dx: number, dy: number) => void
  /** A drag finished, so the next edit is a new undo step. */
  onEditEnd?: () => void
  onDeleteLayer?: (id: string) => void
  onDuplicateLayer?: (id: string) => void
  onUndo?: () => void
  onRedo?: () => void
  onDrawn?: (report: DrawReport) => void
  /** Outline the safe area (design mode). */
  guides?: boolean
  className?: string
}

type Gesture =
  | { kind: 'move'; id: string; startX: number; startY: number; start: Box; last: Box }
  | { kind: 'resize'; id: string; handle: Handle; startX: number; startY: number; start: Box; last: Box }

const CURSORS: Record<Handle, string> = {
  n: 'ns-resize', s: 'ns-resize', e: 'ew-resize', w: 'ew-resize',
  ne: 'nesw-resize', sw: 'nesw-resize', nw: 'nwse-resize', se: 'nwse-resize',
}
/** Handle size and grab size, in screen pixels. */
const HANDLE_PX = 9
const GRAB_PX = 14

function handlePoint(box: Box, handle: Handle): [number, number] {
  const x = handle.includes('w') ? box.x : handle.includes('e') ? box.x + box.width : box.x + box.width / 2
  const y = handle.includes('n') ? box.y : handle.includes('s') ? box.y + box.height : box.y + box.height / 2
  return [x, y]
}

/**
 * The template drawn at full size and scaled down by CSS, with the same code
 * the export uses. In design mode, click a layer to select it, drag it to move,
 * or drag a square handle to resize. Handles and outlines ignore rotation.
 */
export function StudioCanvas({
  definition, values, theme, images, fontsVersion, source, selectedLayerId, onSelectLayer, onMoveLayer, onResizeLayer,
  onNudgeLayer, onEditEnd, onDeleteLayer, onDuplicateLayer, onUndo, onRedo, onDrawn, guides, className,
}: StudioCanvasProps) {
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const gesture = useRef<Gesture | null>(null)
  const hintId = useId()
  const { width, height } = definition.canvas
  const editable = !!onSelectLayer
  // Canvas pixels per screen pixel, so handles and lines keep one size on screen.
  const [scale, setScale] = useState(1)
  const [snapGuides, setSnapGuides] = useState<Guide[]>([])

  useEffect(() => {
    const canvas = canvasRef.current
    if (!canvas || typeof ResizeObserver === 'undefined') return
    const measure = () => {
      const shown = canvas.getBoundingClientRect().width
      if (shown > 0) setScale(Math.round((width / shown) * 1000) / 1000)
    }
    measure()
    const observer = new ResizeObserver(measure)
    observer.observe(canvas)
    return () => observer.disconnect()
  }, [width])

  useEffect(() => {
    const ctx = canvasRef.current?.getContext('2d')
    if (!ctx) return
    const report = drawTemplate(ctx, { definition, values, theme, images, placeholders: true, guides })

    if (source && source.opacity > 0) {
      const [sx, sy, sw, sh] = sourceCrop(source.box, source.image.width, source.image.height)
      ctx.save()
      ctx.globalAlpha = source.opacity
      ctx.drawImage(source.image.source, sx, sy, sw, sh, 0, 0, width, height)
      ctx.restore()
    }

    const selected = editable ? definition.layers.find((l) => l.id === selectedLayerId) : undefined
    if (selected) {
      ctx.save()
      ctx.strokeStyle = '#2563EB'
      ctx.lineWidth = 2 * scale
      ctx.strokeRect(selected.x, selected.y, selected.width, selected.height)
      if (onResizeLayer) {
        const size = HANDLE_PX * scale
        ctx.fillStyle = '#FFFFFF'
        ctx.lineWidth = 1.5 * scale
        for (const handle of HANDLES) {
          const [hx, hy] = handlePoint(selected, handle)
          ctx.fillRect(hx - size / 2, hy - size / 2, size, size)
          ctx.strokeRect(hx - size / 2, hy - size / 2, size, size)
        }
      }
      ctx.restore()
    }
    if (snapGuides.length > 0) {
      ctx.save()
      ctx.strokeStyle = '#06B6D4'
      ctx.lineWidth = 1.5 * scale
      for (const guide of snapGuides) {
        ctx.beginPath()
        if (guide.axis === 'x') {
          ctx.moveTo(guide.position, 0)
          ctx.lineTo(guide.position, height)
        } else {
          ctx.moveTo(0, guide.position)
          ctx.lineTo(width, guide.position)
        }
        ctx.stroke()
      }
      ctx.restore()
    }
    onDrawn?.(report)
    // onDrawn is a callback for the parent, not an input to the drawing.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [definition, values, theme, images, fontsVersion, source, selectedLayerId, width, height, guides, scale, snapGuides, editable, !!onResizeLayer])

  function toCanvas(event: React.PointerEvent<HTMLCanvasElement>): [number, number] {
    const rect = event.currentTarget.getBoundingClientRect()
    return [((event.clientX - rect.left) / rect.width) * width, ((event.clientY - rect.top) / rect.height) * height]
  }

  const selectedLayer = editable ? definition.layers.find((l) => l.id === selectedLayerId) ?? null : null

  function handleAt(x: number, y: number): Handle | null {
    if (!selectedLayer || !onResizeLayer) return null
    const reach = (GRAB_PX / 2) * scale
    for (const handle of HANDLES) {
      const [hx, hy] = handlePoint(selectedLayer, handle)
      if (Math.abs(x - hx) <= reach && Math.abs(y - hy) <= reach) return handle
    }
    return null
  }

  function onPointerDown(event: React.PointerEvent<HTMLCanvasElement>) {
    if (!editable) return
    event.currentTarget.focus({ preventScroll: true })
    const [x, y] = toCanvas(event)
    const handle = handleAt(x, y)
    if (handle && selectedLayer) {
      const { id, x: bx, y: by, width: bw, height: bh } = selectedLayer
      const start = { x: bx, y: by, width: bw, height: bh }
      gesture.current = { kind: 'resize', id, handle, startX: x, startY: y, start, last: start }
      event.currentTarget.setPointerCapture(event.pointerId)
      return
    }
    const layer = layerAt(definition, x, y)
    onSelectLayer?.(layer?.id ?? null)
    if (layer && onMoveLayer) {
      const start = { x: layer.x, y: layer.y, width: layer.width, height: layer.height }
      gesture.current = { kind: 'move', id: layer.id, startX: x, startY: y, start, last: start }
      event.currentTarget.setPointerCapture(event.pointerId)
    }
  }

  function onPointerMove(event: React.PointerEvent<HTMLCanvasElement>) {
    const g = gesture.current
    const [x, y] = toCanvas(event)
    if (!g) {
      if (!editable) return
      const handle = handleAt(x, y)
      event.currentTarget.style.cursor = handle ? CURSORS[handle] : ''
      return
    }
    // Snap to the canvas edges, centre and safe area; Alt turns it off.
    const threshold = Math.max(SNAP_THRESHOLD, 6 * scale)
    if (g.kind === 'move') {
      let box = { ...g.start, x: Math.round(g.start.x + x - g.startX), y: Math.round(g.start.y + y - g.startY) }
      if (!event.altKey) {
        const snapped = snap(box, definition.canvas, 'move', threshold)
        box = snapped.box
        setSnapGuides(snapped.guides)
      } else setSnapGuides([])
      const dx = box.x - g.last.x
      const dy = box.y - g.last.y
      if (dx === 0 && dy === 0) return
      onMoveLayer?.(g.id, dx, dy)
      g.last = box
      return
    }
    const lock = event.shiftKey
    let box = resizeBox(g.start, g.handle, x - g.startX, y - g.startY, { lockAspect: lock })
    // A locked shape cannot also snap an edge without changing shape.
    if (!event.altKey && !lock) {
      const snapped = snap(box, definition.canvas, g.handle, threshold)
      box = snapped.box
      setSnapGuides(snapped.guides)
    } else setSnapGuides([])
    const same = box.x === g.last.x && box.y === g.last.y && box.width === g.last.width && box.height === g.last.height
    if (same) return
    onResizeLayer?.(g.id, box)
    g.last = box
  }

  function endGesture(event: React.PointerEvent<HTMLCanvasElement>) {
    if (!gesture.current) return
    gesture.current = null
    setSnapGuides([])
    if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId)
    onEditEnd?.()
  }

  function onKeyDown(event: React.KeyboardEvent<HTMLCanvasElement>) {
    if (!editable) return
    // Only when the canvas itself has focus, never a field inside the page.
    const target = event.target as HTMLElement
    if (target !== event.currentTarget || /^(input|textarea|select)$/i.test(target.tagName) || target.isContentEditable) return
    const mod = event.metaKey || event.ctrlKey
    const key = event.key.toLowerCase()
    const id = selectedLayer?.id

    if (mod && key === 'z') {
      event.preventDefault()
      if (event.shiftKey) onRedo?.()
      else onUndo?.()
    } else if (mod && key === 'y') {
      event.preventDefault()
      onRedo?.()
    } else if (mod && key === 'd') {
      event.preventDefault()
      if (id) onDuplicateLayer?.(id)
    } else if (event.key === 'Escape') {
      onSelectLayer?.(null)
    } else if (id && (event.key === 'Delete' || event.key === 'Backspace')) {
      event.preventDefault()
      onDeleteLayer?.(id)
    } else if (id && !mod && event.key.startsWith('Arrow')) {
      event.preventDefault()
      const step = event.shiftKey ? 10 : 1
      const dx = event.key === 'ArrowLeft' ? -step : event.key === 'ArrowRight' ? step : 0
      const dy = event.key === 'ArrowUp' ? -step : event.key === 'ArrowDown' ? step : 0
      if (onNudgeLayer) onNudgeLayer(id, dx, dy)
      else onMoveLayer?.(id, dx, dy)
    }
  }

  return (
    <>
      <canvas
        ref={canvasRef}
        width={width}
        height={height}
        role={editable ? 'application' : 'img'}
        aria-label={editable ? 'Design canvas' : 'Template preview'}
        aria-describedby={editable ? hintId : undefined}
        tabIndex={editable ? 0 : undefined}
        onPointerDown={onPointerDown}
        onPointerMove={onPointerMove}
        onPointerUp={endGesture}
        onPointerCancel={endGesture}
        onKeyDown={onKeyDown}
        className={cn(
          'block h-auto max-h-full w-auto max-w-full rounded-md bg-white shadow-sm ring-1 ring-border',
          editable && 'cursor-crosshair touch-none focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
          className,
        )}
        style={{ aspectRatio: `${width} / ${height}` }}
      />
      {editable && (
        <span id={hintId} className="sr-only">
          Arrow keys move the selected layer by 1 pixel, or 10 with Shift. Delete removes it. Command or Control with D
          duplicates it, with Z undoes, and with Shift and Z redoes. Escape clears the selection.
        </span>
      )}
    </>
  )
}
