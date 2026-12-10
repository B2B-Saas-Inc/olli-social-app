import { useState } from 'react'
import { Link } from 'react-router-dom'
import { ImagePlus, Loader2, X } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { Textarea } from '@/components/ui/textarea'
import { LibraryImagePicker } from '@/components/studio/LibraryImagePicker'
import { useUpdateBioPage } from '@/hooks/useBioPage'
import {
  BIO_BUTTON_STYLES, BIO_ICON_STYLES, BIO_PRESETS, BIO_SHAPES, buttonLook, paletteFor, radiusFor,
  type BioButtonStyle, type BioFormText, type BioIconStyle, type BioPage, type BioPalette, type BioPreset, type BioShape, type BioTheme,
} from '@/lib/bioPages'
import { cn } from '@/lib/utils'
import { BioChoiceGroup } from './BioChoiceGroup'
import { BioIcon, brandColor, glyphOnBrand } from './BioIcon'

export interface BioDraft {
  display_name: string
  bio: string
  theme: BioTheme
  avatar_url: string | null
  avatar_asset_id: string | null
  /** The sign-up form's wording, edited in the Sign-ups tab and drawn in the preview. */
  form: BioFormText
}

interface BioDesignTabProps {
  workspaceId: string
  page: BioPage
  draft: BioDraft
  onDraft: (draft: BioDraft) => void
  canEdit: boolean
}

const SAMPLE_NETWORKS = ['instagram', 'linkedin', 'x']

/** The icons as a page would draw them, in the style on offer. */
function IconSample({ style, colors, shape }: { style: BioIconStyle; colors: BioPalette; shape: BioShape }) {
  return (
    <span className="flex gap-1.5 rounded p-2" style={{ background: colors.bg }} aria-hidden>
      {SAMPLE_NETWORKS.map((network) => (
        <span
          key={network}
          className="flex h-8 w-8 items-center justify-center"
          style={{
            borderRadius: `min(${radiusFor(shape)}, 50%)`,
            color: style === 'filled' ? colors.button_text : style === 'brand' ? glyphOnBrand(network) : colors.text,
            background: style === 'filled' ? colors.button_bg : style === 'brand' ? brandColor(network) : undefined,
            border: style === 'outline' ? `2px solid ${colors.text}` : style === 'filled' ? `1px solid ${colors.border}` : undefined,
            boxShadow: style === 'brand' ? `0 0 0 1px ${colors.border}` : undefined,
          }}
        >
          <BioIcon network={network} size={16} />
        </span>
      ))}
    </span>
  )
}

/** A button as a page would draw it, in the style on offer. */
function ButtonSample({ style, colors, shape }: { style: BioButtonStyle; colors: BioPalette; shape: BioShape }) {
  const look = buttonLook(colors, style)
  return (
    <span className="block rounded p-2.5" style={{ background: colors.bg }} aria-hidden>
      <span
        className="block px-2 py-1.5 text-center text-[11px] font-semibold"
        style={{
          borderRadius: radiusFor(shape), background: look.fill, color: look.text, boxShadow: look.shadow,
          border: `${look.width} solid ${look.edge}`,
        }}
      >
        Link
      </span>
    </span>
  )
}

export function BioDesignTab({ workspaceId, page, draft, onDraft, canEdit }: BioDesignTabProps) {
  const save = useUpdateBioPage(workspaceId, 'Design saved.')
  const [picking, setPicking] = useState(false)
  const { theme } = draft
  const colors = paletteFor(theme.preset, page.brand)
  const logo = page.brand.logo_url
  const setTheme = (change: Partial<BioTheme>) => onDraft({ ...draft, theme: { ...theme, ...change } })

  const changed =
    draft.display_name !== page.display_name || draft.bio !== page.bio || draft.avatar_asset_id !== page.avatar_asset_id ||
    (Object.keys(theme) as (keyof BioTheme)[]).some((key) => theme[key] !== page.theme[key])

  const submit = (event: React.FormEvent) => {
    event.preventDefault()
    save.mutate({
      display_name: draft.display_name, bio: draft.bio, theme: draft.theme, avatar_asset_id: draft.avatar_asset_id,
    })
  }

  const presetOptions = [
    {
      value: 'brand' as BioPreset, name: 'Your brand', disabled: !page.brand.configured,
      title: page.brand.configured ? undefined : 'Set up your brand kit first',
      node: <PresetCard palette={page.brand.configured ? page.brand.colors : BIO_PRESETS.light} label="Your brand" />,
    },
    ...(Object.entries(BIO_PRESETS) as [Exclude<BioPreset, 'brand'>, BioPalette][]).map(([value, palette]) => ({
      value: value as BioPreset, name: palette.label, node: <PresetCard palette={palette} label={palette.label} />,
    })),
  ]

  return (
    <form onSubmit={submit} className="space-y-6">
      <fieldset disabled={!canEdit} className="space-y-6">
        <div className="space-y-2">
          <p className="text-sm font-medium" id="bio-picture-label">Picture</p>
          <div className="flex items-center gap-4" aria-labelledby="bio-picture-label" role="group">
            {draft.avatar_url ? (
              <img src={draft.avatar_url} alt="" className="h-16 w-16 rounded-full object-cover" />
            ) : logo && theme.show_logo ? (
              <img src={logo} alt="" className="h-16 w-24 rounded-md border object-contain p-1" />
            ) : (
              <div className="flex h-16 w-16 items-center justify-center rounded-full bg-muted text-muted-foreground"><ImagePlus className="h-6 w-6" /></div>
            )}
            <div className="flex flex-wrap gap-2">
              <Button type="button" variant="outline" size="sm" onClick={() => setPicking(true)}>
                {draft.avatar_url ? 'Change picture' : 'Choose a picture'}
              </Button>
              {draft.avatar_url && (
                <Button type="button" variant="ghost" size="sm" onClick={() => onDraft({ ...draft, avatar_url: null, avatar_asset_id: null })}>
                  <X className="mr-1 h-4 w-4" />Remove
                </Button>
              )}
            </div>
          </div>
          <label className="flex items-start gap-2 text-sm">
            <Switch checked={theme.show_logo} disabled={!logo} onCheckedChange={(show_logo) => setTheme({ show_logo })} className="mt-0.5" />
            <span>
              Show my company logo when there is no picture
              <span className="block text-xs text-muted-foreground">
                {logo
                  ? 'Taken from your company settings.'
                  : <>You have no logo yet. Add one under <Link className="underline" to="/settings?tab=brand">Settings, Brand</Link>.</>}
              </span>
            </span>
          </label>
        </div>

        <div className="space-y-1.5">
          <Label htmlFor="bio-name">Name</Label>
          <Input id="bio-name" value={draft.display_name} maxLength={60} onChange={(e) => onDraft({ ...draft, display_name: e.target.value })} />
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="bio-text">Short description</Label>
          <Textarea id="bio-text" rows={3} value={draft.bio} maxLength={300} onChange={(e) => onDraft({ ...draft, bio: e.target.value })} />
          <p className="text-xs text-muted-foreground">{draft.bio.length} of 300</p>
        </div>

        <div className="space-y-2">
          <p className="text-sm font-medium">Colours</p>
          <BioChoiceGroup
            label="Colours"
            value={theme.preset}
            options={presetOptions}
            onChange={(preset) => setTheme({ preset })}
            className="grid grid-cols-2 gap-2 sm:grid-cols-3"
            optionClassName="rounded-lg border-2 p-2"
          />
          <p className="text-xs text-muted-foreground">
            {page.brand.configured
              ? 'Your brand uses the colours and fonts from your brand kit, and follows it when you change it.'
              : <>Your brand is available once you set up a brand kit under <Link className="underline" to="/settings?tab=brand">Settings, Brand</Link>.</>}
          </p>
        </div>

        <div className="space-y-2">
          <p className="text-sm font-medium">Button shape</p>
          <BioChoiceGroup
            label="Button shape"
            value={theme.shape}
            options={BIO_SHAPES.map((shape) => ({ value: shape.value, name: shape.label, node: shape.label }))}
            onChange={(shape) => setTheme({ shape })}
            className="flex flex-wrap gap-2"
            optionClassName="border-2 px-5 py-2 text-sm"
          />
        </div>

        <div className="space-y-2">
          <p className="text-sm font-medium">Button style</p>
          <BioChoiceGroup
            label="Button style"
            value={theme.button_style}
            options={BIO_BUTTON_STYLES.map((style) => ({
              value: style.value, name: style.label,
              node: <><ButtonSample style={style.value} colors={colors} shape={theme.shape} /><span className="mt-1 block">{style.label}</span></>,
            }))}
            onChange={(button_style) => setTheme({ button_style })}
            className="grid grid-cols-2 gap-2 sm:grid-cols-4"
            optionClassName="rounded-lg border-2 p-2"
          />
        </div>

        <div className="space-y-2">
          <p className="text-sm font-medium">Social icons</p>
          <BioChoiceGroup
            label="Social icon style"
            value={theme.icon_style}
            options={BIO_ICON_STYLES.map((style) => ({
              value: style.value, name: style.label, title: style.hint,
              node: <><IconSample style={style.value} colors={colors} shape={theme.shape} /><span className="mt-1 block">{style.label}</span></>,
            }))}
            onChange={(icon_style) => setTheme({ icon_style })}
            className="grid grid-cols-2 gap-2 sm:grid-cols-4"
            optionClassName="rounded-lg border-2 p-2"
          />
          <p className="text-xs text-muted-foreground">Icons follow the button shape. Add the networks on the Links tab.</p>
        </div>
      </fieldset>

      {canEdit && (
        <Button type="submit" disabled={!changed || save.isPending}>
          {save.isPending && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}Save design
        </Button>
      )}

      <LibraryImagePicker
        open={picking}
        onOpenChange={setPicking}
        title="Choose a picture"
        description="Pick an image from your Library."
        onPick={(asset) => {
          onDraft({ ...draft, avatar_url: asset.thumbnail_url ?? asset.url, avatar_asset_id: asset.id })
          setPicking(false)
        }}
      />
    </form>
  )
}

function PresetCard({ palette, label }: { palette: BioPalette; label: string }) {
  return (
    <>
      <span className="mb-1.5 flex h-10 items-center justify-center rounded" style={{ background: palette.bg, border: `1px solid ${palette.border}` }}>
        <span className={cn('h-3 w-10 rounded-sm')} style={{ background: palette.button_bg, border: `1px solid ${palette.border}` }} />
      </span>
      {label}
    </>
  )
}
