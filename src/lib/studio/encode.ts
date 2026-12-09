// How Studio images are encoded for the Library. They are saved as JPEG, which
// every network takes (Instagram feed posts take nothing else), at the best
// quality that keeps each file under Bluesky's 1,000,000-byte limit, the
// smallest of any network. Downloads stay PNG.

/** A little under Bluesky's limit (MEDIA_RULES.bluesky.image.maxBytes). */
export const PUBLISH_MAX_BYTES = 950_000

/** Tried in order; the first that fits is kept. */
export const JPEG_QUALITIES = [0.92, 0.86, 0.8, 0.74, 0.68, 0.62] as const

/**
 * Encodes at each quality in turn and returns the first blob under +maxBytes+.
 * When none fits, the smallest is returned, and Compose says which networks
 * refuse it.
 */
export async function encodeUnder(
  encode: (quality: number) => Promise<Blob>,
  maxBytes = PUBLISH_MAX_BYTES,
  qualities: readonly number[] = JPEG_QUALITIES,
): Promise<Blob> {
  let smallest: Blob | null = null
  for (const quality of qualities) {
    const blob = await encode(quality)
    if (blob.size <= maxBytes) return blob
    if (!smallest || blob.size < smallest.size) smallest = blob
  }
  if (!smallest) throw new Error('The image could not be made.')
  return smallest
}

/** A file name from a template name: ("Spring sale", "image/jpeg") -> "spring-sale.jpg". */
export function imageName(name: string, type = 'image/png'): string {
  const base = name.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '').slice(0, 60)
  return `${base || 'studio'}.${type === 'image/jpeg' ? 'jpg' : 'png'}`
}
