import type { ComposerMedia } from '@/lib/composer'
import type { MediaSize } from '@/lib/mediaSizes'
import type { Asset, AssetRendition } from '@/types'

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

const known = <T>(value: T | null | undefined): T | undefined => value ?? undefined

export function renditionSize(rendition: AssetRendition): MediaSize {
  return {
    id: rendition.id,
    name: rendition.name,
    main: rendition.main,
    type: known(rendition.file_format),
    bytes: known(rendition.file_size_bytes),
    url: known(rendition.file_url),
    thumbnailUrl: known(rendition.thumbnail_url),
    width: known(rendition.width),
    height: known(rendition.height),
    duration: known(rendition.duration),
  }
}

/** A Library file as Compose holds it. A size of a merged video carries all its sizes. */
export function assetMedia(asset: Asset): ComposerMedia {
  const media: ComposerMedia = {
    id: asset.id,
    name: asset.name,
    type: known(asset.file_format),
    bytes: known(asset.file_size_bytes),
    url: known(asset.file_url),
  }
  if (asset.width && asset.height) Object.assign(media, { width: asset.width, height: asset.height })
  if (asset.duration) media.duration = asset.duration
  if (asset.renditions && asset.renditions.length > 1) media.sizes = asset.renditions.map(renditionSize)
  return media
}
