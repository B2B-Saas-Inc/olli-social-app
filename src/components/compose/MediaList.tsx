import { useRef, useState } from 'react'
import { AlertCircle, ArrowDown, ArrowUp, X } from 'lucide-react'
import { ACCEPTED, mediaFacts, useMediaFiles } from '@/components/compose/MediaAttachment'
import { MediaPicker } from '@/components/compose/MediaPicker'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { ALT_TEXT_PLATFORMS, MAX_FILES, MAX_IMAGES, MAX_UPLOAD_BYTES, formatBytes, type ComposerMedia } from '@/lib/composer'
import { PLATFORM_NAMES } from '@/lib/social'
import type { SocialPlatform } from '@/types'

interface Props {
  workspaceId: string
  files: ComposerMedia[]
  onChange: (update: (current: ComposerMedia[]) => ComposerMedia[]) => void
  /** The networks this post may go to, for the count warnings. */
  platforms: SocialPlatform[]
}

const isVideo = (file: ComposerMedia) => !!file.type?.startsWith('video/')
const move = <T,>(list: T[], from: number, to: number) => {
  const next = [...list]
  const [item] = next.splice(from, 1)
  next.splice(to, 0, item as T)
  return next
}

/** The button that adds a file to a post. Gone once the post can take no more. */
export function AddMedia({ workspaceId, files, onChange, variant }: Omit<Props, 'platforms'> & { variant?: 'outline' | 'ghost' }) {
  const input = useRef<HTMLInputElement>(null)
  const { progress, upload, pick } = useMediaFiles(workspaceId, (media) => onChange((current) => {
    if (current.some((file) => file.id === media.id)) return current
    // A video goes alone, so it takes the place of whatever was attached.
    if (isVideo(media) || current.some(isVideo)) return [media]
    return [...current, media].slice(0, MAX_FILES)
  }))
  if (files.some(isVideo) || files.length >= MAX_FILES) return null

  return (
    <>
      <input
        ref={input}
        type="file"
        multiple
        accept={files.length > 0 ? 'image/jpeg,image/png,image/gif,image/webp' : ACCEPTED}
        className="sr-only"
        aria-label={files.length > 0 ? 'Image files' : 'Image or video files'}
        tabIndex={-1}
        onChange={async (e) => {
          const chosen = [...(e.target.files ?? [])].slice(0, MAX_FILES - files.length || 1)
          e.target.value = ''
          for (const file of chosen) await upload(file)
        }}
      />
      <MediaPicker
        workspaceId={workspaceId}
        variant={variant}
        label={progress !== null ? `Uploading ${Math.round(progress * 100)}%` : files.length ? 'Add image' : 'Add image or video'}
        disabled={progress !== null}
        imagesOnly={files.length > 0}
        uploadHint={files.length
          ? `Images, up to ${MAX_FILES} in one post`
          : `Images, or one MP4 or MOV video up to ${formatBytes(MAX_UPLOAD_BYTES)}`}
        onPick={pick}
        onUpload={() => input.current?.click()}
      />
    </>
  )
}

/**
 * The files of one post, in the order they go out: one video, or several
 * images, each with a description for screen readers.
 */
export function MediaList({ files, onChange, platforms }: Omit<Props, 'workspaceId'>) {
  const [announcement, setAnnouncement] = useState('')
  const video = files.some(isVideo)
  const describes = platforms.length === 0 || platforms.some((platform) => ALT_TEXT_PLATFORMS.includes(platform))
  const over = files.length > 1
    ? platforms.filter((platform) => files.length > MAX_IMAGES[platform])
    : []

  if (files.length === 0) return <p className="sr-only" aria-live="polite">{announcement}</p>

  const reorder = (from: number, to: number) => {
    onChange((current) => move(current, from, to))
    setAnnouncement(`${files[from]?.name ?? 'File'} moved to position ${to + 1} of ${files.length}.`)
  }
  const remove = (index: number) => {
    onChange((current) => current.filter((_, at) => at !== index))
    setAnnouncement(`${files[index]?.name ?? 'File'} removed.`)
  }
  const describe = (index: number, alt: string) =>
    onChange((current) => current.map((file, at) => (at === index ? { ...file, alt } : file)))

  return (
    <div className="space-y-2">
      <ol className="space-y-2" aria-label="Attached files, in the order they are posted">
        {files.map((file, index) => (
          <li key={file.id} className="flex gap-3 rounded-md border p-2">
            {file.url && !isVideo(file) && <img src={file.url} alt="" className="h-16 w-16 shrink-0 rounded border object-cover" />}
            {file.url && isVideo(file) && <video src={file.url} muted preload="metadata" className="h-16 w-16 shrink-0 rounded border object-cover" />}
            <div className="min-w-0 flex-1 space-y-1.5">
              <div className="flex items-start justify-between gap-2">
                <span className="min-w-0">
                  <span className="block truncate text-sm">
                    {files.length > 1 && <span className="mr-1 tabular-nums text-muted-foreground">{index + 1}.</span>}
                    {file.name}
                  </span>
                  {mediaFacts(file) && <span className="block text-xs text-muted-foreground">{mediaFacts(file)}</span>}
                </span>
                <span className="flex shrink-0 items-center">
                  {files.length > 1 && (
                    <>
                      <Button type="button" variant="ghost" size="icon" className="h-8 w-8" disabled={index === 0}
                        aria-label={`Move ${file.name} earlier`} onClick={() => reorder(index, index - 1)}>
                        <ArrowUp className="h-4 w-4" />
                      </Button>
                      <Button type="button" variant="ghost" size="icon" className="h-8 w-8" disabled={index === files.length - 1}
                        aria-label={`Move ${file.name} later`} onClick={() => reorder(index, index + 1)}>
                        <ArrowDown className="h-4 w-4" />
                      </Button>
                    </>
                  )}
                  <Button type="button" variant="ghost" size="icon" className="h-8 w-8" aria-label={`Remove ${file.name}`} onClick={() => remove(index)}>
                    <X className="h-4 w-4" />
                  </Button>
                </span>
              </div>
              {!isVideo(file) && describes && (
                <label className="block text-xs text-muted-foreground">
                  Description for screen readers (alt text)
                  <Textarea
                    maxLength={1000}
                    rows={2}
                    value={file.alt ?? ''}
                    placeholder="What the image shows"
                    className="mt-1 min-h-0 text-sm"
                    onChange={(event) => describe(index, event.target.value)}
                  />
                </label>
              )}
            </div>
          </li>
        ))}
      </ol>

      {over.length > 0 && (
        <ul className="space-y-1" aria-live="polite">
          {over.map((platform) => (
            <li key={platform} className="flex items-start gap-2 text-sm text-destructive">
              <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
              {platform === 'youtube'
                ? 'YouTube takes one video, not several files.'
                : `${PLATFORM_NAMES[platform]} takes up to ${MAX_IMAGES[platform]} images; this post has ${files.length}.`}
            </li>
          ))}
        </ul>
      )}

      {video && <p className="text-xs text-text-secondary">A video goes alone. Remove it to post images instead.</p>}
      {!video && files.length >= MAX_FILES && <p className="text-xs text-text-secondary">{MAX_FILES} images is the most any network takes.</p>}
      <p className="sr-only" aria-live="polite">{announcement}</p>
    </div>
  )
}

/** The files and the button under them, for a form without its own toolbar. */
export function MediaField(props: Props) {
  return (
    <div className="space-y-2">
      <MediaList files={props.files} platforms={props.platforms} onChange={props.onChange} />
      <AddMedia workspaceId={props.workspaceId} files={props.files} onChange={props.onChange} />
    </div>
  )
}
