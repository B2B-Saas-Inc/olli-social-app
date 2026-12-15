// Design-editor controls for RSS binding, the safe area and a picture's focal point.
import { Rss } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Slider } from '@/components/ui/slider'
import { Switch } from '@/components/ui/switch'
import { setLayerEditable, updateLayer } from '@/lib/studio/edit'
import { FEED_TOKENS, hasTokens } from '@/lib/studio/feed'
import type { ImageLayer, SafeArea, StudioDefinition, TextLayer } from '@/lib/studio/types'
import { Choice, NumberField, Section } from './DesignControls'

const TEXT_TOKENS = FEED_TOKENS.filter((t) => t.token !== 'image')

/**
 * Binds a text or image layer to RSS items. A bound layer is also made a
 * fill-in field, so the item's words land in the form and can be changed.
 */
export function FeedBindingControls({
  layer, definition, onChange,
}: { layer: TextLayer | ImageLayer; definition: StudioDefinition; onChange: (definition: StudioDefinition) => void }) {
  const bound = layer.type === 'image' ? layer.bind === '{{image}}' : hasTokens(layer.bind)

  function setBinding(bind: string | undefined) {
    let next = updateLayer(definition, layer.id, (l) => ({
      ...l, bind: bind || undefined, if_empty: bind ? (l as TextLayer).if_empty ?? 'sample' : undefined,
    }) as TextLayer | ImageLayer)
    if (bind && hasTokens(bind) && !layer.field) next = setLayerEditable(next, layer.id, true)
    onChange(next)
  }

  return (
    <div className="space-y-2 rounded-md border bg-muted/30 p-3">
      <p className="flex items-center gap-1.5 text-xs font-medium"><Rss className="h-3.5 w-3.5 text-primary" /> From an RSS feed</p>
      {layer.type === 'image' ? (
        <label className="flex items-center justify-between gap-2 text-sm">
          <span>Use the item's picture <code className="text-xs">{'{{image}}'}</code></span>
          <Switch checked={bound} onCheckedChange={(on) => setBinding(on ? '{{image}}' : undefined)} />
        </label>
      ) : (
        <>
          <label className="block space-y-1">
            <span className="text-xs text-muted-foreground">Feed text, e.g. {'{{title}}'} or By {'{{author}}'}</span>
            <Input className="h-8 px-2 text-sm" maxLength={500} value={layer.bind ?? ''} placeholder="Not from the feed"
              onChange={(e) => setBinding(e.target.value)} />
          </label>
          <div className="flex flex-wrap gap-1">
            {TEXT_TOKENS.map((t) => (
              <Button key={t.token} type="button" variant="outline" size="sm" className="h-6 px-2 text-[11px]" title={t.description}
                onClick={() => setBinding(`${layer.bind ? `${layer.bind} ` : ''}{{${t.token}}}`)}>
                {t.label}
              </Button>
            ))}
          </div>
          {layer.bind && !bound && <p className="text-xs text-amber-700">Add a {'{{token}}'} to take words from the feed.</p>}
        </>
      )}
      {bound && (
        <Choice label="When the item has nothing for it" value={layer.if_empty ?? 'sample'}
          options={[{ value: 'sample', label: 'Show the template’s own' }, { value: 'hide', label: 'Hide the layer' }]}
          onChange={(if_empty) => onChange(updateLayer(definition, layer.id, (l) => ({ ...l, if_empty }) as TextLayer | ImageLayer))} />
      )}
    </div>
  )
}

/** Keep-inside-safe-area switch and, for pictures, the focal point. */
export function FitControls({
  layer, definition, onChange,
}: { layer: TextLayer | ImageLayer; definition: StudioDefinition; onChange: (definition: StudioDefinition) => void }) {
  const set = (patch: Partial<Pick<ImageLayer, 'ignore_safe_area' | 'focus'>>) =>
    onChange(updateLayer(definition, layer.id, (l) => ({ ...l, ...patch }) as TextLayer | ImageLayer))
  const focus = layer.type === 'image' ? layer.focus ?? { x: 0.5, y: 0.5 } : null

  return (
    <div className="space-y-3">
      {definition.canvas.safe_area && (
        <label className="flex items-center justify-between gap-2 text-sm">
          <span>
            Keep inside the safe area
            <span className="block text-xs text-muted-foreground">Off lets it run to the edge, like a full-bleed photo.</span>
          </span>
          <Switch checked={!layer.ignore_safe_area} onCheckedChange={(on) => set({ ignore_safe_area: on ? undefined : true })} />
        </label>
      )}
      {focus && (
        <div className="space-y-2">
          <span className="text-xs text-muted-foreground">
            Focus: the part of the picture kept in view ({Math.round(focus.x * 100)}% across, {Math.round(focus.y * 100)}% down)
          </span>
          <Slider value={[Math.round(focus.x * 100)]} min={0} max={100} step={5} aria-label="Focus across"
            onValueChange={([v]) => set({ focus: { x: (v ?? 50) / 100, y: focus.y } })} />
          <Slider value={[Math.round(focus.y * 100)]} min={0} max={100} step={5} aria-label="Focus down"
            onValueChange={([v]) => set({ focus: { x: focus.x, y: (v ?? 50) / 100 } })} />
        </div>
      )}
    </div>
  )
}

const NO_AREA: SafeArea = { top: 0, right: 0, bottom: 0, left: 0 }

/** Insets text and pictures keep inside, with presets for common placements. */
export function SafeAreaSection({ definition, onChange }: { definition: StudioDefinition; onChange: (definition: StudioDefinition) => void }) {
  const { width, height } = definition.canvas
  const area = definition.canvas.safe_area ?? NO_AREA
  const apply = (next: SafeArea | undefined) => {
    const empty = !next || Object.values(next).every((v) => v === 0)
    const canvas = { ...definition.canvas }
    if (empty) delete canvas.safe_area
    else canvas.safe_area = next
    onChange({ ...definition, canvas })
  }
  const even = Math.round(Math.min(width, height) * 0.06)
  const presets: { label: string; area: SafeArea | undefined }[] = [
    { label: 'None', area: undefined },
    { label: 'Even margin', area: { top: even, right: even, bottom: even, left: even } },
    // Stories and Reels cover about the top 14% and bottom 20% with the app's own controls.
    { label: 'Stories & Reels', area: { top: Math.round(height * 0.14), right: even, bottom: Math.round(height * 0.2), left: even } },
  ]
  const half = (n: number) => Math.floor(n / 2) - 1

  return (
    <Section title="Safe area">
      <p className="text-xs text-muted-foreground">
        Text and pictures stay inside it, shrinking to fit. The pink dashed line shows it here; it is never in the image.
      </p>
      <div className="flex flex-wrap gap-1">
        {presets.map((p) => (
          <Button key={p.label} type="button" variant="outline" size="sm" className="h-7 px-2 text-xs" onClick={() => apply(p.area)}>
            {p.label}
          </Button>
        ))}
      </div>
      <div className="grid grid-cols-4 gap-2">
        <NumberField label="Top" value={area.top} min={0} max={half(height)} onChange={(top) => apply({ ...area, top })} />
        <NumberField label="Right" value={area.right} min={0} max={half(width)} onChange={(right) => apply({ ...area, right })} />
        <NumberField label="Bottom" value={area.bottom} min={0} max={half(height)} onChange={(bottom) => apply({ ...area, bottom })} />
        <NumberField label="Left" value={area.left} min={0} max={half(width)} onChange={(left) => apply({ ...area, left })} />
      </div>
    </Section>
  )
}
