import { useEffect, useRef, useState } from 'react'
import { Download, EyeOff, FolderPlus, ImageIcon, Loader2, PenSquare, Rss, Sparkles, X } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { cn } from '@/lib/utils'
import type { LoadedImage } from '@/lib/studio/draw'
import { imageKey, isHidden } from '@/lib/studio/fill'
import type { FillValue, FillValues, StudioField } from '@/lib/studio/types'

export type ExportAction = 'download' | 'library' | 'compose'

interface FillPanelProps {
  fields: StudioField[]
  values: FillValues
  /** The template's own words and pictures, for showing a hidden field again. */
  samples: FillValues
  onChange: (key: string, value: FillValue | undefined) => void
  /** Decoded images by image key, for the small previews. */
  images: ReadonlyMap<string, LoadedImage>
  /** "Fill from an RSS feed", when the template has feed layers. */
  feedSection?: React.ReactNode
  onPickImage: (field: StudioField) => void
  onSuggest: (topic: string) => void
  suggesting: boolean
  onExport: (action: ExportAction) => void
  exporting: ExportAction | null
  exportDisabled: boolean
  /** Text that was cut to fit: the field it came from, if any, and a name for it. */
  cut: { key: string | null; label: string }[]
  /** How many sizes Compose and the Library get, and the one on show, e.g. "9:16". */
  sizeCount: number
  shownSize: string
}

/** The form for making a new image from a template, and the ways out. */
export function FillPanel({
  fields, values, samples, onChange, images, feedSection, onPickImage, onSuggest, suggesting, onExport, exporting,
  exportDisabled, cut, sizeCount, shownSize,
}: FillPanelProps) {
  const [topic, setTopic] = useState('')
  const canvasFields = fields.filter((f) => f.key !== 'caption')
  const caption = fields.find((f) => f.key === 'caption')
  const hasText = fields.some((f) => f.kind !== 'image')
  const captionText = typeof values.caption === 'string' ? values.caption : ''

  return (
    <div className="space-y-6">
      {feedSection}
      {hasText && (
        <section className="rounded-lg border bg-muted/30 p-4">
          <Label htmlFor="studio-topic" className="flex items-center gap-1.5">
            <Sparkles className="h-4 w-4 text-primary" /> Write the words with AI
          </Label>
          <p className="mt-1 text-xs text-muted-foreground">
            Say what this post is about. Olli writes every text field in your voice. One AI request.
          </p>
          <form
            className="mt-3 flex gap-2"
            onSubmit={(e) => {
              e.preventDefault()
              if (topic.trim()) onSuggest(topic.trim())
            }}
          >
            <Input
              id="studio-topic"
              value={topic}
              maxLength={500}
              onChange={(e) => setTopic(e.target.value)}
              placeholder="e.g. Our webinar on hiring, Thursday at 2pm"
            />
            <Button type="submit" disabled={suggesting || !topic.trim()}>
              {suggesting ? <Loader2 className="h-4 w-4 animate-spin" /> : 'Write'}
            </Button>
          </form>
        </section>
      )}

      {canvasFields.length > 0 && (
        <section className="space-y-4">
          <h3 className="text-sm font-semibold">On the image</h3>
          {canvasFields.map((field) => (
            <FieldInput
              key={field.key}
              field={field}
              value={values[field.key]}
              onChange={(value) => onChange(field.key, value)}
              onShow={() => onChange(field.key, samples[field.key])}
              thumbnail={imageFor(values[field.key], images)}
              onPickImage={() => onPickImage(field)}
              cut={cut.some((c) => c.key === field.key)}
            />
          ))}
        </section>
      )}

      {caption && (
        <section className="space-y-2">
          <div className="flex items-baseline justify-between">
            <Label htmlFor="studio-caption" className="text-sm font-semibold">Post text</Label>
            <span className="text-xs text-muted-foreground">Goes with the image in Compose</span>
          </div>
          <Textarea
            id="studio-caption"
            rows={5}
            value={captionText}
            maxLength={caption.max_chars}
            onChange={(e) => onChange('caption', e.target.value)}
          />
        </section>
      )}

      <section className="space-y-2 border-t pt-4">
        {cut.length > 0 && (
          <p className="rounded-md bg-amber-50 px-3 py-2 text-xs text-amber-800">
            Some words did not fit the {shownSize} size and were cut: {cut.map((c) => c.label).join(', ')}. Shorten them to show everything.
          </p>
        )}
        <Button
          className="w-full"
          onClick={() => onExport('compose')}
          disabled={exportDisabled || !!exporting || (!!caption && !captionText.trim())}
          title={caption && !captionText.trim() ? 'Write the post text first' : undefined}
        >
          {exporting === 'compose' ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <PenSquare className="mr-2 h-4 w-4" />}
          Open in Compose
        </Button>
        {sizeCount > 1 && (
          <p className="text-xs text-muted-foreground">
            Makes all {sizeCount} sizes as one stack. Compose sends each network the size that fits it, and you can change it there.
          </p>
        )}
        <div className="grid grid-cols-2 gap-2">
          <Button variant="outline" onClick={() => onExport('library')} disabled={exportDisabled || !!exporting}>
            {exporting === 'library' ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <FolderPlus className="mr-2 h-4 w-4" />}
            {sizeCount > 1 ? `Save ${sizeCount} sizes` : 'Save to Library'}
          </Button>
          <Button variant="outline" onClick={() => onExport('download')} disabled={exportDisabled || !!exporting}>
            {exporting === 'download' ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <Download className="mr-2 h-4 w-4" />}
            {sizeCount > 1 ? `Download ${shownSize} PNG` : 'Download PNG'}
          </Button>
        </div>
      </section>
    </div>
  )
}

function imageFor(value: FillValues[string] | undefined, images: ReadonlyMap<string, LoadedImage>): LoadedImage | null {
  const key = imageKey(value)
  return key ? images.get(key) ?? null : null
}

/** A small cover-cropped preview of a decoded image. */
function Thumb({ image }: { image: LoadedImage }) {
  const ref = useRef<HTMLCanvasElement>(null)
  useEffect(() => {
    const ctx = ref.current?.getContext('2d')
    if (!ctx) return
    const side = Math.min(image.width, image.height)
    ctx.drawImage(image.source, (image.width - side) / 2, (image.height - side) / 2, side, side, 0, 0, 112, 112)
  }, [image])
  return <canvas ref={ref} width={112} height={112} className="h-full w-full" aria-hidden="true" />
}

interface FieldInputProps {
  field: StudioField
  value: FillValues[string] | undefined
  onChange: (value: FillValue | undefined) => void
  /** Shows a hidden field again with the template's own content. */
  onShow: () => void
  thumbnail: LoadedImage | null
  onPickImage: () => void
  cut: boolean
}

function FieldInput({ field, value, onChange, onShow, thumbnail, onPickImage, cut }: FieldInputProps) {
  const id = `studio-field-${field.key}`

  if (isHidden(value)) {
    return (
      <div className="space-y-1.5">
        <Label>{field.label}</Label>
        <div className="flex items-center gap-2 rounded-md border border-dashed px-3 py-2 text-xs text-muted-foreground">
          <EyeOff className="h-4 w-4 shrink-0" />
          <span className="flex-1">Hidden: the feed item has nothing for it.</span>
          <Button type="button" variant="ghost" size="sm" className="h-7" onClick={onShow}>Show</Button>
        </div>
      </div>
    )
  }

  if (field.kind === 'image') {
    const picked = !!imageKey(value)
    const fromFeed = !!value && typeof value === 'object' && 'feed_item_id' in value
    return (
      <div className="space-y-1.5">
        <Label className="flex items-center gap-1.5">
          {field.label}
          {fromFeed && (
            <span className="flex items-center gap-1 rounded bg-primary/10 px-1.5 text-[10px] font-medium text-primary">
              <Rss className="h-3 w-3" /> feed item
            </span>
          )}
        </Label>
        <div className="flex items-center gap-3">
          <div className="flex h-14 w-14 shrink-0 items-center justify-center overflow-hidden rounded-md border bg-muted">
            {thumbnail ? <Thumb image={thumbnail} /> : <ImageIcon className="h-5 w-5 text-muted-foreground" />}
          </div>
          <Button type="button" variant="outline" size="sm" onClick={onPickImage}>
            {picked ? 'Change image' : 'Choose image'}
          </Button>
          {picked && (
            <Button type="button" variant="ghost" size="sm" onClick={() => onChange(undefined)} aria-label={`Clear ${field.label}`}>
              <X className="h-4 w-4" />
            </Button>
          )}
        </div>
        {field.hint && <p className="text-xs text-muted-foreground">{field.hint}</p>}
      </div>
    )
  }

  const text = typeof value === 'string' ? value : ''
  const limit = field.max_chars
  const length = Array.from(text).length
  const Control = field.kind === 'long_text' ? Textarea : Input
  return (
    <div className="space-y-1.5">
      <div className="flex items-baseline justify-between">
        <Label htmlFor={id}>{field.label}</Label>
        {limit && (
          <span className={cn('text-xs tabular-nums', length > limit ? 'text-destructive' : 'text-muted-foreground')}>
            {length}/{limit}
          </span>
        )}
      </div>
      <Control
        id={id}
        value={text}
        onChange={(e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) => onChange(e.target.value)}
        aria-invalid={cut || (limit ? length > limit : false)}
        className={cn(cut && 'border-amber-500')}
      />
      {field.hint && <p className="text-xs text-muted-foreground">{field.hint}</p>}
    </div>
  )
}
