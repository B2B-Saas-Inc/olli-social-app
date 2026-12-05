import type { ComposerMedia } from '@/lib/composer'
import type { Asset } from '@/types'

type Measured = Pick<ComposerMedia, 'width' | 'height' | 'duration'>

/** Reads a picture's size, or a video's size and length. Empty when the browser cannot. */
export function measureMedia(url: string, type: string): Promise<Measured> {
  return new Promise((resolve) => {
    const timer = window.setTimeout(() => resolve({}), 15_000)
    const done = (measured: Measured) => {
      window.clearTimeout(timer)
      resolve(measured)
    }
    if (type.startsWith('video/')) {
      const video = document.createElement('video')
      video.preload = 'metadata'
      video.onloadedmetadata = () => done({
        width: video.videoWidth || undefined,
        height: video.videoHeight || undefined,
        duration: Number.isFinite(video.duration) ? video.duration : undefined,
      })
      video.onerror = () => done({})
      video.src = url
    } else if (type.startsWith('image/')) {
      const image = new Image()
      image.onload = () => done({ width: image.naturalWidth, height: image.naturalHeight })
      image.onerror = () => done({})
      image.src = url
    } else {
      done({})
    }
  })
}

export function assetMedia(asset: Asset): ComposerMedia {
  return {
    id: asset.id,
    name: asset.name,
    type: asset.file_format ?? undefined,
    bytes: asset.file_size_bytes ?? undefined,
    url: asset.file_url ?? undefined,
  }
}
