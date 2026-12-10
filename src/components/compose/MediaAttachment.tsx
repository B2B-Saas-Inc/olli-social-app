import { useRef, useState } from 'react'
import { X } from 'lucide-react'
import toast from 'react-hot-toast'
import { assetsApi } from '@/api/assets'
import { MediaPicker } from '@/components/compose/MediaPicker'
import { Button } from '@/components/ui/button'
import { MAX_UPLOAD_BYTES, formatBytes, formatDuration, type ComposerMedia } from '@/lib/composer'
import { assetMedia, measureMedia } from '@/lib/mediaInfo'
import { apiErrorMessage } from '@/utils/apiError'
import type { Asset } from '@/types'

interface Props {
  thumbnail?: boolean
  workspaceId: string
  value: ComposerMedia | null
  onChange: (media: ComposerMedia | null) => void
}

export const ACCEPTED = 'image/jpeg,image/png,image/gif,image/webp,video/mp4,video/quicktime'
const THUMBNAIL_TYPES = ['image/jpeg', 'image/png']
const MAX_THUMBNAIL_BYTES = 2 * 1024 * 1024

/**
 * Uploads a file to the Library, or reads a Library file, and hands it on as
 * Compose media with its shape measured. thumbnail limits it to a YouTube thumbnail.
 */
export function useMediaFiles(workspaceId: string, onFile: (media: ComposerMedia) => void, thumbnail = false) {
  const [progress, setProgress] = useState<number | null>(null)

  const upload = async (file: File) => {
    if (thumbnail && (!THUMBNAIL_TYPES.includes(file.type) || file.size > MAX_THUMBNAIL_BYTES)) {
      toast.error('Choose a JPEG or PNG thumbnail up to 2 MB.')
      return
    }
    if (file.size > MAX_UPLOAD_BYTES) {
      toast.error(`That file is ${formatBytes(file.size)}. Files up to ${formatBytes(MAX_UPLOAD_BYTES)} can be posted.`)
      return
    }
    setProgress(0)
    const local = URL.createObjectURL(file)
    try {
      const measured = await measureMedia(local, file.type)
      const form = new FormData()
      form.append('asset[name]', file.name.slice(0, 255))
      form.append('asset[asset_type]', file.type.startsWith('video/') ? 'video' : 'image')
      form.append('asset[file]', file)
      const asset = await assetsApi.createWithFile(workspaceId, form, setProgress)
      const media = assetMedia(asset)
      onFile({ ...media, type: media.type ?? file.type, bytes: media.bytes ?? file.size, ...measured })
    } catch (error) {
      toast.error(apiErrorMessage(error, 'The file did not upload.'))
    } finally {
      URL.revokeObjectURL(local)
      setProgress(null)
    }
  }

  // Older Library files have no stored shape, so it is read from the file as an upload's is.
  const pick = async (asset: Asset) => {
    const media = assetMedia(asset)
    if (thumbnail && (!THUMBNAIL_TYPES.includes(media.type ?? '') || (media.bytes ?? 0) > MAX_THUMBNAIL_BYTES)) {
      toast.error('Choose a JPEG or PNG thumbnail up to 2 MB.')
      return
    }
    const measured = !media.width && media.url && media.type ? await measureMedia(media.url, media.type).catch(() => ({})) : {}
    onFile({ ...media, ...measured })
  }

  return { progress, upload, pick }
}

/** One line of what is known about a file: size, shape, length. */
export function mediaFacts(value: ComposerMedia): string {
  return [
    value.bytes !== undefined && formatBytes(value.bytes),
    value.width && value.height && `${value.width}×${value.height}`,
    value.duration !== undefined && formatDuration(value.duration),
  ].filter(Boolean).join(' · ')
}

/** Attaches one image or video to a post: picked from the Library, or uploaded to it first. */
export function MediaAttachment({ workspaceId, value, onChange, thumbnail = false }: Props) {
  const input = useRef<HTMLInputElement>(null)
  const { progress, upload, pick: pickFromLibrary } = useMediaFiles(workspaceId, onChange, thumbnail)

  const facts = value && mediaFacts(value)

  return (
    <div className="flex flex-wrap items-center gap-3">
      <input
        ref={input}
        type="file"
        accept={thumbnail ? 'image/jpeg,image/png' : ACCEPTED}
        className="sr-only"
        aria-label={thumbnail ? 'Thumbnail file' : 'Image or video file'}
        tabIndex={-1}
        onChange={(e) => {
          const file = e.target.files?.[0]
          if (file) upload(file)
          e.target.value = ''
        }}
      />
      {value && (
        <div className="flex min-w-0 items-center gap-3">
          {value.url && value.type?.startsWith('image/') && (
            <img src={value.url} alt="" className="h-14 w-14 shrink-0 rounded-md border object-cover" />
          )}
          {value.url && value.type?.startsWith('video/') && (
            <video src={value.url} muted preload="metadata" className="h-14 w-14 shrink-0 rounded-md border object-cover" />
          )}
          <span className="min-w-0">
            <span className="block max-w-64 truncate text-sm">{value.name}</span>
            {facts && <span className="block text-xs text-muted-foreground">{facts}</span>}
          </span>
        </div>
      )}
      <MediaPicker
        workspaceId={workspaceId}
        label={progress !== null ? `Uploading ${Math.round(progress * 100)}%` : value ? 'Replace' : thumbnail ? 'Choose thumbnail' : 'Add image or video'}
        disabled={progress !== null}
        imagesOnly={thumbnail}
        selectedId={value?.id}
        uploadHint={thumbnail ? 'JPEG or PNG, up to 2 MB' : `Images or MP4 and MOV videos, up to ${formatBytes(MAX_UPLOAD_BYTES)}`}
        onPick={pickFromLibrary}
        onUpload={() => input.current?.click()}
      />
      {value && (
        <Button type="button" variant="ghost" size="sm" onClick={() => onChange(null)}>
          <X className="mr-1 h-3.5 w-3.5" /> Remove
        </Button>
      )}
    </div>
  )
}
