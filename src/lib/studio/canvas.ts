// Browser-only helpers around drawTemplate: decoding pictures and making PNGs.
import { drawTemplate } from './draw.ts'
import type { DrawOptions, DrawReport, LoadedImage } from './draw.ts'

export async function decodeImage(blob: Blob): Promise<LoadedImage> {
  const bitmap = await createImageBitmap(blob)
  return { source: bitmap, width: bitmap.width, height: bitmap.height }
}

/** Draws the template at full size and returns it as a PNG. */
export async function renderPng(options: DrawOptions, maxEdge?: number): Promise<{ blob: Blob; report: DrawReport }> {
  const { width, height } = options.definition.canvas
  const scale = maxEdge ? Math.min(1, maxEdge / Math.max(width, height)) : 1
  const canvas = document.createElement('canvas')
  canvas.width = Math.round(width * scale)
  canvas.height = Math.round(height * scale)
  const ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('This browser cannot draw images.')
  ctx.scale(scale, scale)
  const report = drawTemplate(ctx, { ...options, placeholders: false })
  const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, 'image/png'))
  if (!blob) throw new Error('The image could not be made.')
  return { blob, report }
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
  const base = name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 60)
  return `${base || 'studio'}.png`
}
