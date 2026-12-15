import { useEffect, useRef } from 'react'
import { drawTemplate } from '@/lib/studio/draw'
import type { DrawReport, LoadedImage } from '@/lib/studio/draw'
import { layerAt, sourceCrop } from '@/lib/studio/edit'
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
  onDrawn?: (report: DrawReport) => void
  /** Outline the safe area (design mode). */
  guides?: boolean
  className?: string
}

/**
 * The template drawn at full size and scaled down by CSS, with the same code
 * the export uses. In design mode, click a layer to select it and drag to move it.
 */
export function StudioCanvas({
  definition, values, theme, images, fontsVersion, source, selectedLayerId, onSelectLayer, onMoveLayer, onDrawn, guides,
  className,
}: StudioCanvasProps) {
  const canvasRef = useRef<HTMLCanvasElement>(null)
  const drag = useRef<{ id: string; x: number; y: number } | null>(null)
  const { width, height } = definition.canvas
  const editable = !!onSelectLayer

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

    const selected = definition.layers.find((l) => l.id === selectedLayerId)
    if (selected) {
      const line = Math.max(2, width / 400)
      ctx.save()
      ctx.strokeStyle = '#2563EB'
      ctx.lineWidth = line
      ctx.setLineDash([line * 4, line * 2])
      ctx.strokeRect(selected.x, selected.y, selected.width, selected.height)
      ctx.restore()
    }
    onDrawn?.(report)
    // onDrawn is a callback for the parent, not an input to the drawing.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [definition, values, theme, images, fontsVersion, source, selectedLayerId, width, height, guides])

  function toCanvas(event: React.PointerEvent<HTMLCanvasElement>): [number, number] {
    const rect = event.currentTarget.getBoundingClientRect()
    return [((event.clientX - rect.left) / rect.width) * width, ((event.clientY - rect.top) / rect.height) * height]
  }

  function onPointerDown(event: React.PointerEvent<HTMLCanvasElement>) {
    if (!editable) return
    const [x, y] = toCanvas(event)
    const layer = layerAt(definition, x, y)
    onSelectLayer?.(layer?.id ?? null)
    if (layer && onMoveLayer) {
      drag.current = { id: layer.id, x, y }
      event.currentTarget.setPointerCapture(event.pointerId)
    }
  }

  function onPointerMove(event: React.PointerEvent<HTMLCanvasElement>) {
    if (!drag.current || !onMoveLayer) return
    const [x, y] = toCanvas(event)
    const dx = Math.round(x - drag.current.x)
    const dy = Math.round(y - drag.current.y)
    if (dx === 0 && dy === 0) return
    onMoveLayer(drag.current.id, dx, dy)
    drag.current = { ...drag.current, x: drag.current.x + dx, y: drag.current.y + dy }
  }

  function endDrag(event: React.PointerEvent<HTMLCanvasElement>) {
    if (!drag.current) return
    drag.current = null
    if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId)
  }

  return (
    <canvas
      ref={canvasRef}
      width={width}
      height={height}
      role="img"
      aria-label="Template preview"
      onPointerDown={onPointerDown}
      onPointerMove={onPointerMove}
      onPointerUp={endDrag}
      onPointerCancel={endDrag}
      className={cn(
        'block h-auto max-h-full w-auto max-w-full rounded-md bg-white shadow-sm ring-1 ring-border',
        editable && 'cursor-crosshair touch-none',
        className,
      )}
      style={{ aspectRatio: `${width} / ${height}` }}
    />
  )
}
