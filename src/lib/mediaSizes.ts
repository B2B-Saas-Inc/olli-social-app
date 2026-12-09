// The sizes of a merged video or a Studio image, and which one each network gets.
// app/services/assets/size_choice.rb makes the same choice for drafts sent
// from the server; keep the two in step.
import type { SocialPlatform } from '@/types'

export interface MediaSize {
  id: string
  name?: string
  main?: boolean
  type?: string
  bytes?: number
  url?: string
  thumbnailUrl?: string
  width?: number
  height?: number
  /** Seconds. */
  duration?: number
}

/** The shape each network shows videos best in, as width / height. */
export const TARGET_RATIOS: Partial<Record<SocialPlatform, number>> = {
  instagram: 9 / 16,
  youtube: 16 / 9,
  twitter: 16 / 9,
  linkedin: 1,
  facebook: 1,
}

/**
 * The same for a picture in the feed. Instagram takes images from 4:5 to
 * 1.91:1 only, so its 9:16 is for videos (Reels) alone.
 */
export const IMAGE_TARGET_RATIOS: Partial<Record<SocialPlatform, number>> = {
  instagram: 4 / 5,
  facebook: 4 / 5,
  threads: 4 / 5,
  twitter: 16 / 9,
  linkedin: 1,
  bluesky: 1,
}

const NAMED_RATIOS: [string, number][] = [
  ['16:9', 16 / 9], ['9:16', 9 / 16], ['1:1', 1], ['4:5', 4 / 5], ['5:4', 5 / 4],
  ['4:3', 4 / 3], ['3:4', 3 / 4], ['3:2', 3 / 2], ['2:3', 2 / 3], ['1.91:1', 1.91], ['21:9', 21 / 9],
]

/** "16:9" for a common shape, else the ratio itself; empty before it is measured. */
export function aspectLabel(width?: number, height?: number): string {
  if (!width || !height) return ''
  const ratio = width / height
  const named = NAMED_RATIOS.find(([, value]) => Math.abs(ratio / value - 1) < 0.02)
  if (named) return named[0]
  return ratio >= 1 ? `${Number(ratio.toFixed(2))}:1` : `1:${Number((1 / ratio).toFixed(2))}`
}

/** "9:16 · 1080×1920", or the file's name while its shape is unknown. */
export function sizeLabel(size: MediaSize): string {
  const shape = aspectLabel(size.width, size.height)
  return shape ? `${shape} · ${size.width}×${size.height}` : (size.name ?? 'Size')
}

const measured = (size: MediaSize) => !!size.width && !!size.height

/**
 * The size whose shape is nearest the network's, the larger on a tie. Undefined
 * when the network has no preferred shape or no size has been measured.
 */
export function bestFit(platform: SocialPlatform, sizes: MediaSize[]): MediaSize | undefined {
  const target = (sizes[0]?.type?.startsWith('image/') ? IMAGE_TARGET_RATIOS : TARGET_RATIOS)[platform]
  if (!target) return undefined
  let best: MediaSize | undefined
  let bestKey: [number, number] = [Infinity, 0]
  for (const size of sizes.filter(measured)) {
    const distance = Math.round(Math.abs(Math.log((size.width! / size.height!) / target)) * 10_000) / 10_000
    const pixels = size.width! * size.height!
    if (distance < bestKey[0] || (distance === bestKey[0] && pixels > bestKey[1])) {
      best = size
      bestKey = [distance, pixels]
    }
  }
  return best
}
