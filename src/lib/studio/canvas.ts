// Browser-only helpers around drawTemplate: decoding pictures and making image files.
import { drawTemplate } from './draw.ts'
import type { DrawOptions, DrawReport, LoadedImage } from './draw.ts'
import { encodeUnder, imageName } from './encode.ts'

export async function decodeImage(blob: Blob): Promise<LoadedImage> {
  const bitmap = await createImageBitmap(blob)
  return { source: bitmap, width: bitmap.width, height: bitmap.height }
}

function drawCanvas(options: DrawOptions, maxEdge?: number): { canvas: HTMLCanvasElement; report: DrawReport } {
  const { width, height } = options.definition.canvas
  const scale = maxEdge ? Math.min(1, maxEdge / Math.max(width, height)) : 1
  const canvas = document.createElement('canvas')
  canvas.width = Math.round(width * scale)
  canvas.height = Math.round(height * scale)
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('This browser cannot draw images.')
  ctx.scale(scale, scale)
  const report = drawTemplate(ctx, { ...options, placeholders: false })
  return { canvas, report }
}

function toBlob(canvas: HTMLCanvasElement, type: string, quality?: number): Promise<Blob> {
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => (blob ? resolve(blob) : reject(new Error('The image could not be made.'))), type, quality)
  })
}

/** Draws the template and returns it as a PNG: for downloads and thumbnails. */
export async function renderPng(options: DrawOptions, maxEdge?: number): Promise<{ blob: Blob; report: DrawReport }> {
  const { canvas, report } = drawCanvas(options, maxEdge)
  return { blob: await toBlob(canvas, 'image/png'), report }
}

/**
 * Draws the template at full size as a JPEG every network takes, under the
 * size limit in encode.ts. A see-through colour is laid on white, as JPEG has
 * no transparency.
 */
export async function renderJpeg(options: DrawOptions): Promise<{ blob: Blob; report: DrawReport }> {
  const { canvas, report } = drawCanvas(options)
  const ctx = canvas.getContext('2d')!
  ctx.setTransform(1, 0, 0, 1, 0, 0)
  ctx.globalCompositeOperation = 'destination-over'
  ctx.fillStyle = '#FFFFFF'
  ctx.fillRect(0, 0, canvas.width, canvas.height)
  ctx.globalCompositeOperation = 'source-over'
  return { blob: await encodeUnder((quality) => toBlob(canvas, 'image/jpeg', quality)), report }
}

export function downloadBlob(blob: Blob, filename: string): void {
  const url = URL.createObjectURL(blob)
  const link = document.createElement('a')
  link.href = url
  link.download = filename
  document.body.appendChild(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

/** A file name from a template name: "Spring sale" -> "spring-sale.png". */
export function pngName(name: string): string {
  return imageName(name, 'image/png')
}
