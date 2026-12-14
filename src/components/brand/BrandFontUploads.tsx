import { useMemo, useRef, useState } from 'react'
import toast from 'react-hot-toast'
import { FileType2, Loader2, Trash2, Upload } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Choice } from '@/components/studio/DesignControls'
import { useDeleteBrandFont, useUploadBrandFont } from '@/hooks/useBrandKit'
import {
  FONT_CATEGORIES, FONT_EXTENSIONS, FONT_WEIGHTS, WEIGHT_NAMES, faceLabel, familyStack, fontFileProblem, groupUploads, guessFace,
  type FontCategory, type UploadedFont,
} from '@/lib/brandFonts'
import { apiErrorMessage } from '@/utils/apiError'

interface BrandFontUploadsProps {
  workspaceId: string
  uploads: UploadedFont[]
  canEdit: boolean
  /** Families the kit uses now, so deleting one can say what happens. */
  inUse: string[]
}

interface Draft {
  file: File
  family: string
  weight: string
  style: 'normal' | 'italic'
  category: FontCategory
}

const WEIGHT_OPTIONS = FONT_WEIGHTS.map((w) => ({ value: String(w), label: `${WEIGHT_NAMES[w]} (${w})` }))
const STYLE_OPTIONS = [{ value: 'normal', label: 'Upright' }, { value: 'italic', label: 'Italic' }]
const ACCEPT = FONT_EXTENSIONS.map((e) => `.${e}`).join(',')

/**
 * The workspace's own font files, grouped by family, and the form that adds
 * one. Each file is one weight and style; a family can have several.
 */
export function BrandFontUploads({ workspaceId, uploads, canEdit, inUse }: BrandFontUploadsProps) {
  const upload = useUploadBrandFont(workspaceId)
  const remove = useDeleteBrandFont(workspaceId)
  const families = useMemo(() => groupUploads(uploads), [uploads])
  const fileInput = useRef<HTMLInputElement>(null)
  const [draft, setDraft] = useState<Draft | null>(null)
  const [problem, setProblem] = useState<string | null>(null)

  const pick = (file: File | undefined) => {
    if (!file) return
    const refused = fontFileProblem(file)
    setProblem(refused)
    if (refused) { setDraft(null); return }
    const guess = guessFace(file.name)
    const known = families.find((f) => f.family.toLowerCase() === guess.family.toLowerCase())
    setDraft({
      file, family: known?.family ?? guess.family, weight: String(guess.weight), style: guess.style,
      category: known?.category ?? 'sans-serif',
    })
  }

  const submit = (event: React.FormEvent) => {
    event.preventDefault()
    if (!draft) return
    upload.mutate(
      { file: draft.file, family: draft.family.trim(), weight: Number(draft.weight), style: draft.style, category: draft.category },
      {
        onSuccess: (font) => {
          toast.success(`${font.family} ${faceLabel(font).toLowerCase()} uploaded`)
          setDraft(null)
        },
        onError: (error) => setProblem(apiErrorMessage(error, 'The font could not be uploaded.')),
      },
    )
  }

  const deleteFace = (font: UploadedFont, lastOfFamily: boolean) => {
    const used = lastOfFamily && inUse.some((f) => f.toLowerCase() === font.family.toLowerCase())
    const message = used
      ? `Delete ${font.family} ${faceLabel(font).toLowerCase()}? It is your brand font, so your brand falls back to Inter until you pick another.`
      : `Delete ${font.family} ${faceLabel(font).toLowerCase()}?`
    if (!window.confirm(message)) return
    remove.mutate(font.id, {
      onSuccess: () => toast.success('Font deleted'),
      onError: (error) => toast.error(apiErrorMessage(error, 'The font could not be deleted.')),
    })
  }

  return (
    <div className="space-y-3">
      <h4 className="text-sm font-medium">Your fonts</h4>
      {families.length === 0 ? (
        <p className="text-sm text-muted-foreground">
          No fonts uploaded yet.{canEdit && ' Upload your own font files to use a typeface that isn’t on Google Fonts.'}
        </p>
      ) : (
        <ul className="divide-y rounded-md border">
          {families.map((family) => (
            <li key={family.family} className="space-y-1.5 px-3 py-2.5">
              <p className="text-sm font-medium" style={{ fontFamily: familyStack(family.family, family.category) }}>{family.family}</p>
              <ul className="flex flex-wrap gap-1.5" aria-label={`${family.family} files`}>
                {family.faces.map((font) => (
                  <li key={font.id} className="inline-flex items-center gap-1 rounded-full border bg-muted/40 py-0.5 pl-2.5 pr-1 text-xs">
                    <span>{faceLabel(font)}</span>
                    <span className="uppercase text-muted-foreground">{font.format}</span>
                    {canEdit ? (
                      <button
                        type="button"
                        onClick={() => deleteFace(font, family.faces.length === 1)}
                        disabled={remove.isPending}
                        className="ml-0.5 rounded-full p-1 text-muted-foreground hover:bg-muted hover:text-destructive focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
                        aria-label={`Delete ${family.family} ${faceLabel(font).toLowerCase()}`}
                      >
                        <Trash2 className="h-3 w-3" aria-hidden />
                      </button>
                    ) : <span className="w-1" />}
                  </li>
                ))}
              </ul>
            </li>
          ))}
        </ul>
      )}

      {canEdit && (
        <div className="space-y-3">
          <input
            ref={fileInput}
            type="file"
            accept={ACCEPT}
            className="sr-only"
            tabIndex={-1}
            aria-label="Font file"
            onChange={(event) => {
              pick(event.target.files?.[0])
              event.target.value = ''
            }}
          />
          {!draft && (
            <Button type="button" variant="outline" size="sm" onClick={() => fileInput.current?.click()}>
              <Upload className="mr-1.5 h-3.5 w-3.5" aria-hidden /> Upload a font file
            </Button>
          )}
          {problem && <p className="text-sm text-destructive" role="alert">{problem}</p>}

          {draft && (
            <form onSubmit={submit} className="space-y-3 rounded-md border bg-muted/30 p-3" aria-label="Upload a font">
              <p className="flex items-center gap-2 text-sm">
                <FileType2 className="h-4 w-4 text-muted-foreground" aria-hidden />
                <span className="truncate">{draft.file.name}</span>
                <span className="text-xs text-muted-foreground">{Math.max(1, Math.round(draft.file.size / 1024))} KB</span>
              </p>
              <div className="grid gap-3 sm:grid-cols-2">
                <label className="space-y-1 sm:col-span-2">
                  <span className="text-xs text-muted-foreground">Family name</span>
                  <Input
                    value={draft.family}
                    maxLength={60}
                    required
                    onChange={(e) => setDraft({ ...draft, family: e.target.value })}
                    className="h-8"
                  />
                </label>
                <Choice label="Weight" value={draft.weight} options={WEIGHT_OPTIONS} onChange={(weight) => setDraft({ ...draft, weight })} />
                <Choice label="Style" value={draft.style} options={STYLE_OPTIONS} onChange={(style) => setDraft({ ...draft, style: style as Draft['style'] })} />
                <Choice
                  label="Looks closest to"
                  value={draft.category}
                  options={FONT_CATEGORIES}
                  onChange={(category) => setDraft({ ...draft, category })}
                  className="sm:col-span-2"
                />
              </div>
              <p className="text-xs text-muted-foreground">
                “Looks closest to” picks the system font shown while yours loads. Upload each weight and style you use as its own file, with the same family name.
              </p>
              <div className="flex flex-wrap gap-2">
                <Button type="submit" size="sm" disabled={upload.isPending || !draft.family.trim()}>
                  {upload.isPending && <Loader2 className="mr-1.5 h-3.5 w-3.5 animate-spin" aria-hidden />}
                  Upload
                </Button>
                <Button type="button" variant="ghost" size="sm" disabled={upload.isPending} onClick={() => { setDraft(null); setProblem(null) }}>
                  Cancel
                </Button>
              </div>
            </form>
          )}

          <p className="text-xs text-muted-foreground">
            WOFF2, WOFF, TTF or OTF, up to 5 MB each. Only upload fonts your company has the rights to use on the web and in images. Images that automations make read TTF, OTF and WOFF files most reliably.
          </p>
        </div>
      )}
    </div>
  )
}
