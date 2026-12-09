import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import toast from 'react-hot-toast'
import { ImageIcon, Loader2 } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Choice, PALETTE_LABELS } from '@/components/studio/DesignControls'
import { LibraryImagePicker } from '@/components/studio/LibraryImagePicker'
import { useBrandKit, useUpdateBrandKit } from '@/hooks/useBrandKit'
import { useRole } from '@/hooks/useRole'
import { useWorkspace } from '@/hooks/useWorkspace'
import { PALETTE_KEYS, STUDIO_FONTS } from '@/lib/studio/types'
import type { Palette, StudioFonts } from '@/lib/studio/types'
import { apiErrorMessage } from '@/utils/apiError'

const FONT_OPTIONS = STUDIO_FONTS.map((f) => ({ value: f, label: f }))

/**
 * The company's colours, fonts and logo, kept once. Studio templates switch to
 * them with "Use my brand", and a Link in bio page draws itself from them.
 */
export function BrandTab() {
  const { workspaceId } = useWorkspace()
  const { isAdmin } = useRole()
  const kitQuery = useBrandKit(workspaceId)
  const save = useUpdateBrandKit(workspaceId)
  const kit = kitQuery.data

  const [palette, setPalette] = useState<Palette | null>(null)
  const [fonts, setFonts] = useState<StudioFonts | null>(null)
  const [logo, setLogo] = useState<{ id: string | null; url: string | null } | null>(null)
  const [picking, setPicking] = useState(false)

  useEffect(() => {
    if (!kit) return
    setPalette(kit.palette)
    setFonts(kit.fonts)
    setLogo({ id: kit.logo_asset_id, url: kit.logo_url })
  }, [kit])

  if (kitQuery.isLoading) return <LoadingSpinner />
  if (!kit || !palette || !fonts || !logo) {
    return <p className="text-sm text-destructive" role="alert">The brand kit could not be loaded. Try again in a minute.</p>
  }

  const changed =
    PALETTE_KEYS.some((key) => palette[key] !== kit.palette[key]) || fonts.heading !== kit.fonts.heading ||
    fonts.body !== kit.fonts.body || logo.id !== kit.logo_asset_id

  return (
    <div className="max-w-2xl space-y-4">
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Brand kit</CardTitle>
          <CardDescription>
            {isAdmin
              ? 'Your colours, fonts and logo, kept in one place. Studio templates with "Use my brand" on and your Link in bio page draw themselves from them.'
              : 'Your company\'s colours, fonts and logo. Studio templates and the Link in bio page use them. A workspace admin can change them.'}
          </CardDescription>
        </CardHeader>
        <CardContent className="space-y-6">
          <section aria-labelledby="brand-logo" className="space-y-2">
            <h3 id="brand-logo" className="text-sm font-medium">Logo</h3>
            <div className="flex items-center gap-3">
              <div className="flex h-16 w-24 items-center justify-center overflow-hidden rounded-md border bg-muted">
                {logo.url ? <img src={logo.url} alt="Your logo" className="h-full w-full object-contain" />
                  : <ImageIcon className="h-5 w-5 text-muted-foreground" aria-hidden />}
              </div>
              <div className="space-y-1.5">
                <p className="text-sm text-muted-foreground">
                  {logo.id ? 'A logo chosen from your Library.' : logo.url ? 'Your company logo.' : 'No logo yet.'}
                  {' '}
                  <Link to="/settings?tab=company" className="underline">Company settings</Link> holds the company logo.
                </p>
                {isAdmin && (
                  <div className="flex flex-wrap gap-2">
                    <Button type="button" variant="outline" size="sm" onClick={() => setPicking(true)}>
                      {logo.id ? 'Choose another' : 'Use a Library image instead'}
                    </Button>
                    {logo.id && (
                      <Button type="button" variant="ghost" size="sm" onClick={() => setLogo({ id: null, url: null })}>
                        Use the company logo
                      </Button>
                    )}
                  </div>
                )}
              </div>
            </div>
          </section>

          <section aria-labelledby="brand-colours" className="space-y-2">
            <h3 id="brand-colours" className="text-sm font-medium">Colours</h3>
            <div className="grid grid-cols-5 gap-2 sm:max-w-md">
              {PALETTE_KEYS.map((key) => (
                <label key={key} className="flex flex-col items-center gap-1 text-center text-xs text-muted-foreground">
                  <span className="relative h-11 w-11 overflow-hidden rounded-full border shadow-sm" style={{ backgroundColor: palette[key] }}>
                    {isAdmin && (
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
            <p className="text-xs text-muted-foreground">
              On a Link in bio page the background, text, primary (buttons) and accent (highlighted links) colours are used. If a colour would be hard to read, the page quietly uses black or white instead.
            </p>
          </section>

          <section aria-labelledby="brand-fonts" className="space-y-2">
            <h3 id="brand-fonts" className="text-sm font-medium">Fonts</h3>
            {isAdmin ? (
              <div className="grid gap-3 sm:max-w-md sm:grid-cols-2">
                <Choice label="Heading font" value={fonts.heading} options={FONT_OPTIONS} onChange={(heading) => setFonts({ ...fonts, heading })} />
                <Choice label="Body font" value={fonts.body} options={FONT_OPTIONS} onChange={(body) => setFonts({ ...fonts, body })} />
              </div>
            ) : (
              <p className="text-sm">Headings in {fonts.heading}, body text in {fonts.body}.</p>
            )}
            <p className="text-xs text-muted-foreground">
              A Link in bio page never loads a web font, because that would tell the font's host who visited. Visitors who have the font see it; everyone else sees a close match.
            </p>
          </section>

          {isAdmin && (
            <Button
              disabled={!changed || save.isPending}
              onClick={() =>
                save.mutate({ palette, fonts, logo_asset_id: logo.id }, {
                  onSuccess: () => toast.success('Brand kit saved'),
                  onError: (error) => toast.error(apiErrorMessage(error, 'The brand kit could not be saved.')),
                })
              }
            >
              {save.isPending && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
              Save brand kit
            </Button>
          )}
        </CardContent>
      </Card>

      <LibraryImagePicker
        open={picking}
        onOpenChange={setPicking}
        title="Choose your logo"
        description="A PNG with a transparent background looks best."
        onPick={(asset) => setLogo({ id: asset.id, url: asset.thumbnail_url || asset.file_url || asset.url })}
      />
    </div>
  )
}
