import { useEffect, useState } from 'react'
import toast from 'react-hot-toast'
import { ImageIcon, Loader2 } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { useUpdateStudioBrandKit } from '@/hooks/useStudio'
import { useWorkspace } from '@/hooks/useWorkspace'
import { apiErrorMessage } from '@/utils/apiError'
import { PALETTE_KEYS, STUDIO_FONTS } from '@/lib/studio/types'
import type { StudioBrandKit, StudioFonts, Palette } from '@/lib/studio/types'
import { Choice, PALETTE_LABELS } from './DesignControls'
import { LibraryImagePicker } from './LibraryImagePicker'

interface BrandKitDialogProps {
  open: boolean
  onOpenChange: (open: boolean) => void
  kit: StudioBrandKit | undefined
  /** Thumbnail of the current logo, when known. */
  logoThumbnail: string | null
  canEdit: boolean
}

const FONT_OPTIONS = STUDIO_FONTS.map((f) => ({ value: f, label: f }))

/** The workspace's colours, fonts and logo that any template can switch to. */
export function BrandKitDialog({ open, onOpenChange, kit, logoThumbnail, canEdit }: BrandKitDialogProps) {
  const { workspaceId } = useWorkspace()
  const save = useUpdateStudioBrandKit(workspaceId)
  const [palette, setPalette] = useState<Palette | null>(null)
  const [fonts, setFonts] = useState<StudioFonts | null>(null)
  const [logo, setLogo] = useState<{ id: string | null; thumbnail: string | null } | null>(null)
  const [pickerOpen, setPickerOpen] = useState(false)

  useEffect(() => {
    if (!open || !kit) return
    setPalette(kit.palette)
    setFonts(kit.fonts)
    setLogo({ id: kit.logo_asset_id, thumbnail: logoThumbnail })
  }, [open, kit, logoThumbnail])

  if (!kit || !palette || !fonts || !logo) return null

  return (
    <>
      <Dialog open={open} onOpenChange={onOpenChange}>
        <DialogContent className="max-w-lg">
          <DialogHeader>
            <DialogTitle>Brand kit</DialogTitle>
            <DialogDescription>
              {canEdit
                ? 'Templates with "Use my brand" on are drawn in these colours and fonts, with this logo in logo slots.'
                : 'Templates with "Use my brand" on use these. A workspace admin can change them.'}
            </DialogDescription>
          </DialogHeader>

          <div className="space-y-5">
            <div className="grid grid-cols-5 gap-2">
              {PALETTE_KEYS.map((key) => (
                <label key={key} className="flex flex-col items-center gap-1 text-center text-xs text-muted-foreground">
                  <span className="relative h-11 w-11 overflow-hidden rounded-full border shadow-sm" style={{ backgroundColor: palette[key] }}>
                    {canEdit && (
                      <input
                        type="color"
                        value={palette[key].slice(0, 7)}
                        onChange={(e) => setPalette({ ...palette, [key]: e.target.value.toUpperCase() })}
                        className="absolute inset-0 cursor-pointer opacity-0"
                        aria-label={`${PALETTE_LABELS[key]} colour`}
                      />
                    )}
                  </span>
                  {PALETTE_LABELS[key]}
                </label>
              ))}
            </div>

            {canEdit ? (
              <div className="grid grid-cols-2 gap-3">
                <Choice label="Heading font" value={fonts.heading} options={FONT_OPTIONS} onChange={(heading) => setFonts({ ...fonts, heading })} />
                <Choice label="Body font" value={fonts.body} options={FONT_OPTIONS} onChange={(body) => setFonts({ ...fonts, body })} />
              </div>
            ) : (
              <p className="text-sm">Headings in {fonts.heading}, body text in {fonts.body}.</p>
            )}

            <div className="flex items-center gap-3">
              <div className="flex h-14 w-14 items-center justify-center overflow-hidden rounded-md border bg-muted">
                {logo.thumbnail ? <img src={logo.thumbnail} alt="Brand logo" className="h-full w-full object-contain" />
                  : <ImageIcon className="h-5 w-5 text-muted-foreground" />}
              </div>
              {canEdit ? (
                <div className="flex gap-2">
                  <Button variant="outline" size="sm" onClick={() => setPickerOpen(true)}>
                    {logo.id ? 'Change logo' : 'Choose logo'}
                  </Button>
                  {logo.id && <Button variant="ghost" size="sm" onClick={() => setLogo({ id: null, thumbnail: null })}>Remove</Button>}
                </div>
              ) : (
                <span className="text-sm text-muted-foreground">{logo.id ? 'Logo' : 'No logo yet'}</span>
              )}
            </div>
          </div>

          <DialogFooter>
            <Button variant="outline" onClick={() => onOpenChange(false)}>{canEdit ? 'Cancel' : 'Close'}</Button>
            {canEdit && (
              <Button
                disabled={save.isPending}
                onClick={() =>
                  save.mutate({ palette, fonts, logo_asset_id: logo.id }, {
                    onSuccess: () => {
                      toast.success('Brand kit saved')
                      onOpenChange(false)
                    },
                    onError: (error) => toast.error(apiErrorMessage(error, 'The brand kit could not be saved.')),
                  })
                }
              >
                {save.isPending && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
                Save brand kit
              </Button>
            )}
          </DialogFooter>
        </DialogContent>
      </Dialog>

      <LibraryImagePicker
        open={pickerOpen}
        onOpenChange={setPickerOpen}
        title="Choose your logo"
        description="A PNG with a transparent background looks best."
        onPick={(asset) => setLogo({ id: asset.id, thumbnail: asset.thumbnail_url || asset.file_url || asset.url })}
      />
    </>
  )
}
