import { ArrowDown, ArrowUp, ImageIcon, Loader2, Shapes, Trash2, Type } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Slider } from '@/components/ui/slider'
import { Switch } from '@/components/ui/switch'
import { Textarea } from '@/components/ui/textarea'
import { cn } from '@/lib/utils'
import { removeLayer, restack, setLayerEditable, updateLayer } from '@/lib/studio/edit'
import { PALETTE_KEYS, STUDIO_FONTS } from '@/lib/studio/types'
import type { ImageLayer, Palette, ShapeLayer, StudioDefinition, StudioLayer, TextLayer, TextStyle } from '@/lib/studio/types'
import { Choice, ColorField, NumberField, PALETTE_LABELS, Section } from './DesignControls'
import { FeedBindingControls, FitControls, SafeAreaSection } from './FeedBindingControls'
import { hasTokens } from '@/lib/studio/feed'

interface DesignPanelProps {
  definition: StudioDefinition
  onChange: (definition: StudioDefinition) => void
  /** The palette the canvas is drawn with: the brand kit's when it is switched on. */
  shownPalette: Palette
  usingBrandKit: boolean
  selectedLayerId: string | null
  onSelectLayer: (id: string | null) => void
  sourceOpacity: number
  onSourceOpacity: (opacity: number) => void
  hasSource: boolean
  onPickLayerImage: (layer: ImageLayer) => void
  dirty: boolean
  saving: boolean
  onSave: () => void
  onDiscard: () => void
}

const FONT_OPTIONS = STUDIO_FONTS.map((f) => ({ value: f, label: f }))
const LAYER_ICONS = { text: Type, image: ImageIcon, shape: Shapes }

/** Changes the template itself: colours, fonts and every layer. */
export function DesignPanel(props: DesignPanelProps) {
  const { definition, onChange, shownPalette, usingBrandKit, selectedLayerId, onSelectLayer } = props
  const selected = definition.layers.find((l) => l.id === selectedLayerId) ?? null
  const change = (id: string, patch: (layer: StudioLayer) => StudioLayer) => onChange(updateLayer(definition, id, patch))

  return (
    <div className="space-y-4">
      <div className="flex gap-2">
        <Button className="flex-1" onClick={props.onSave} disabled={!props.dirty || props.saving}>
          {props.saving && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
          Save design
        </Button>
        <Button variant="outline" onClick={props.onDiscard} disabled={!props.dirty || props.saving}>
          Discard
        </Button>
      </div>

      {props.hasSource && (
        <Section title="Compare with the screenshot">
          <Slider
            value={[Math.round(props.sourceOpacity * 100)]}
            min={0}
            max={100}
            step={5}
            onValueChange={([v]) => props.onSourceOpacity((v ?? 0) / 100)}
            aria-label="Screenshot opacity"
          />
          <p className="text-xs text-muted-foreground">Lays the original post over the design to line things up.</p>
        </Section>
      )}

      <Section title="Colours">
        {usingBrandKit && (
          <p className="text-xs text-muted-foreground">
            "Use my brand" is on, so the canvas shows the brand kit. These are the template's own colours.
          </p>
        )}
        <div className="grid grid-cols-5 gap-2">
          {PALETTE_KEYS.map((key) => (
            <label key={key} className="flex flex-col items-center gap-1 text-center text-[11px] text-muted-foreground">
              <span className="relative h-9 w-9 overflow-hidden rounded-full border shadow-sm" style={{ backgroundColor: definition.palette[key] }}>
                <input
                  type="color"
                  value={definition.palette[key].slice(0, 7)}
                  onChange={(e) => onChange({ ...definition, palette: { ...definition.palette, [key]: e.target.value.toUpperCase() } })}
                  className="absolute inset-0 cursor-pointer opacity-0"
                  aria-label={`${PALETTE_LABELS[key]} colour`}
                />
              </span>
              {PALETTE_LABELS[key]}
            </label>
          ))}
        </div>
      </Section>

      <Section title="Fonts">
        <div className="grid grid-cols-2 gap-2">
          <Choice label="Headings" value={definition.fonts.heading} options={FONT_OPTIONS}
            onChange={(heading) => onChange({ ...definition, fonts: { ...definition.fonts, heading } })} />
          <Choice label="Body" value={definition.fonts.body} options={FONT_OPTIONS}
            onChange={(body) => onChange({ ...definition, fonts: { ...definition.fonts, body } })} />
        </div>
      </Section>

      <SafeAreaSection definition={definition} onChange={onChange} />

      <Section title="Layers">
        <ul className="max-h-56 space-y-1 overflow-y-auto">
          {[...definition.layers].reverse().map((layer) => {
            const Icon = LAYER_ICONS[layer.type]
            const field = layer.type !== 'shape' && layer.field
            return (
              <li key={layer.id}>
                <button
                  type="button"
                  onClick={() => onSelectLayer(layer.id)}
                  className={cn(
                    'flex w-full items-center gap-2 rounded-md px-2 py-1.5 text-left text-sm hover:bg-accent',
                    layer.id === selectedLayerId && 'bg-accent font-medium',
                  )}
                >
                  <Icon className="h-4 w-4 shrink-0 text-muted-foreground" />
                  <span className="min-w-0 flex-1 truncate">{layerTitle(layer)}</span>
                  {layer.type !== 'shape' && hasTokens(layer.bind) && (
                    <span className="rounded bg-orange-100 px-1.5 text-[10px] font-medium text-orange-800">feed</span>
                  )}
                  {field && <span className="rounded bg-primary/10 px-1.5 text-[10px] font-medium text-primary">fill in</span>}
                </button>
              </li>
            )
          })}
        </ul>
        <p className="text-xs text-muted-foreground">Click a layer on the canvas to select it; drag to move it.</p>
      </Section>

      {selected && (
        <LayerInspector
          key={selected.id}
          layer={selected}
          palette={shownPalette}
          definition={definition}
          onChange={onChange}
          change={(patch) => change(selected.id, patch)}
          onDeselect={() => onSelectLayer(null)}
          onPickImage={props.onPickLayerImage}
        />
      )}
    </div>
  )
}

function layerTitle(layer: StudioLayer): string {
  if (layer.name) return layer.name
  if (layer.type === 'text') return layer.text.slice(0, 40) || 'Text'
  if (layer.type === 'image') return layer.brand === 'logo' ? 'Logo' : 'Image'
  return layer.shape === 'ellipse' ? 'Circle' : layer.shape === 'line' ? 'Line' : 'Box'
}

interface InspectorProps {
  layer: StudioLayer
  palette: Palette
  definition: StudioDefinition
  onChange: (definition: StudioDefinition) => void
  change: (patch: (layer: StudioLayer) => StudioLayer) => void
  onDeselect: () => void
  onPickImage: (layer: ImageLayer) => void
}

function LayerInspector({ layer, palette, definition, onChange, change, onDeselect, onPickImage }: InspectorProps) {
  const set = <K extends keyof StudioLayer>(key: K, value: StudioLayer[K]) => change((l) => ({ ...l, [key]: value }) as StudioLayer)

  return (
    <Section
      title={`Selected: ${layerTitle(layer)}`}
      action={
        <div className="flex gap-1">
          <Button variant="ghost" size="icon" className="h-7 w-7" aria-label="Bring forward"
            onClick={() => onChange(restack(definition, layer.id, 1))}><ArrowUp className="h-4 w-4" /></Button>
          <Button variant="ghost" size="icon" className="h-7 w-7" aria-label="Send backward"
            onClick={() => onChange(restack(definition, layer.id, -1))}><ArrowDown className="h-4 w-4" /></Button>
          <Button variant="ghost" size="icon" className="h-7 w-7 text-destructive" aria-label="Delete layer"
            onClick={() => {
              onChange(removeLayer(definition, layer.id))
              onDeselect()
            }}><Trash2 className="h-4 w-4" /></Button>
        </div>
      }
    >
      <label className="block space-y-1">
        <span className="text-xs text-muted-foreground">Name</span>
        <Input className="h-8 px-2 text-sm" value={layer.name ?? ''} maxLength={60}
          onChange={(e) => set('name', e.target.value || undefined)} />
      </label>

      {layer.type !== 'shape' && (
        <label className="flex items-center justify-between gap-2 text-sm">
          <span>
            Fill in each time
            <span className="block text-xs text-muted-foreground">Off keeps it as fixed design.</span>
          </span>
          <Switch checked={!!layer.field} onCheckedChange={(on) => onChange(setLayerEditable(definition, layer.id, on))} />
        </label>
      )}

      <div className="grid grid-cols-4 gap-2">
        <NumberField label="X" value={layer.x} onChange={(v) => set('x', v)} />
        <NumberField label="Y" value={layer.y} onChange={(v) => set('y', v)} />
        <NumberField label="Width" value={layer.width} min={1} onChange={(v) => set('width', v)} />
        <NumberField label="Height" value={layer.height} min={1} onChange={(v) => set('height', v)} />
        <NumberField label="Rotate" value={layer.rotation} min={-360} max={360} onChange={(v) => set('rotation', v)} />
        <NumberField label="Opacity %" value={Math.round(layer.opacity * 100)} min={0} max={100}
          onChange={(v) => set('opacity', v / 100)} />
      </div>

      {layer.type !== 'shape' && (
        <>
          <FeedBindingControls layer={layer} definition={definition} onChange={onChange} />
          <FitControls layer={layer} definition={definition} onChange={onChange} />
        </>
      )}

      {layer.type === 'text' && <TextControls layer={layer} palette={palette} change={change} />}
      {layer.type === 'image' && <ImageControls layer={layer} change={change} onPickImage={onPickImage} />}
      {layer.type === 'shape' && <ShapeControls layer={layer} palette={palette} change={change} />}
    </Section>
  )
}

function TextControls({ layer, palette, change }: { layer: TextLayer; palette: Palette; change: InspectorProps['change'] }) {
  const style = (patch: Partial<TextStyle>) => change((l) => ({ ...(l as TextLayer), style: { ...(l as TextLayer).style, ...patch } }))
  const fontOptions = [
    { value: 'heading', label: 'Heading font' },
    { value: 'body', label: 'Body font' },
    ...FONT_OPTIONS,
  ]

  return (
    <div className="space-y-3">
      <label className="block space-y-1">
        <span className="text-xs text-muted-foreground">{layer.field ? 'Starting text' : 'Text'}</span>
        <Textarea rows={2} value={layer.text} maxLength={2000}
          onChange={(e) => change((l) => ({ ...(l as TextLayer), text: e.target.value }))} />
      </label>
      <div className="grid grid-cols-2 gap-2">
        <Choice label="Font" value={layer.style.font} options={fontOptions} onChange={(font) => style({ font })} />
        <Choice label="Weight" value={String(layer.style.weight)}
          options={[100, 200, 300, 400, 500, 600, 700, 800, 900].map((w) => ({ value: String(w), label: String(w) }))}
          onChange={(w) => style({ weight: Number(w) })} />
      </div>
      <div className="grid grid-cols-4 gap-2">
        <NumberField label="Size" value={layer.style.size} min={6} max={400}
          onChange={(size) => style({ size, min_size: Math.min(layer.style.min_size, size) })} />
        <NumberField label="Smallest" value={layer.style.min_size} min={6} max={layer.style.size}
          onChange={(min_size) => style({ min_size })} />
        <NumberField label="Line height" value={layer.style.line_height} min={0.7} max={3} step={0.05}
          onChange={(line_height) => style({ line_height })} />
        <NumberField label="Max lines" value={layer.style.max_lines} min={0} max={20}
          onChange={(max_lines) => style({ max_lines })} />
      </div>
      <div className="grid grid-cols-3 gap-2">
        <Choice label="Align" value={layer.style.align}
          options={[{ value: 'left', label: 'Left' }, { value: 'center', label: 'Centre' }, { value: 'right', label: 'Right' }]}
          onChange={(align) => style({ align })} />
        <Choice label="Vertical" value={layer.style.vertical_align}
          options={[{ value: 'top', label: 'Top' }, { value: 'middle', label: 'Middle' }, { value: 'bottom', label: 'Bottom' }]}
          onChange={(vertical_align) => style({ vertical_align })} />
        <Choice label="Case" value={layer.style.transform}
          options={[{ value: 'none', label: 'As typed' }, { value: 'uppercase', label: 'UPPER' }, { value: 'lowercase', label: 'lower' }]}
          onChange={(transform) => style({ transform })} />
      </div>
      <label className="flex items-center gap-2 text-sm">
        <Switch checked={layer.style.italic} onCheckedChange={(italic) => style({ italic })} /> Italic
      </label>
      <ColorField label="Colour" value={layer.style.color} palette={palette} onChange={(color) => style({ color: color ?? 'palette.text' })} />
      <ColorField label="Highlight behind text" value={layer.style.background} palette={palette} allowNone
        onChange={(background) => style({ background })} />
    </div>
  )
}

function ImageControls({ layer, change, onPickImage }: { layer: ImageLayer; change: InspectorProps['change']; onPickImage: (layer: ImageLayer) => void }) {
  const set = (patch: Partial<ImageLayer>) => change((l) => ({ ...(l as ImageLayer), ...patch }))
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-2 gap-2">
        <Choice label="Fit" value={layer.fit}
          options={[{ value: 'cover', label: 'Fill the box' }, { value: 'contain', label: 'Show it all' }]}
          onChange={(fit) => set({ fit })} />
        <NumberField label="Corner radius" value={layer.radius} min={0} max={2000} onChange={(radius) => set({ radius })} />
      </div>
      <label className="flex items-center justify-between gap-2 text-sm">
        <span>
          Brand logo
          <span className="block text-xs text-muted-foreground">Shows the brand kit's logo when "Use my brand" is on.</span>
        </span>
        <Switch checked={layer.brand === 'logo'} onCheckedChange={(on) => set({ brand: on ? 'logo' : undefined })} />
      </label>
      <label className="block space-y-1">
        <span className="text-xs text-muted-foreground">Label when empty</span>
        <Input className="h-8 px-2 text-sm" maxLength={80} value={layer.placeholder ?? ''}
          onChange={(e) => set({ placeholder: e.target.value || undefined })} />
      </label>
      <div className="flex gap-2">
        <Button type="button" variant="outline" size="sm" onClick={() => onPickImage(layer)}>
          {layer.asset_id ? 'Change starting image' : 'Choose starting image'}
        </Button>
        {layer.asset_id && (
          <Button type="button" variant="ghost" size="sm" onClick={() => set({ asset_id: undefined })}>Remove</Button>
        )}
      </div>
    </div>
  )
}

function ShapeControls({ layer, palette, change }: { layer: ShapeLayer; palette: Palette; change: InspectorProps['change'] }) {
  const set = (patch: Partial<ShapeLayer>) => change((l) => ({ ...(l as ShapeLayer), ...patch }))
  return (
    <div className="space-y-3">
      <div className="grid grid-cols-2 gap-2">
        <Choice label="Shape" value={layer.shape}
          options={[{ value: 'rect', label: 'Box' }, { value: 'ellipse', label: 'Circle' }, { value: 'line', label: 'Line' }]}
          onChange={(shape) => set({ shape })} />
        <NumberField label="Corner radius" value={layer.radius} min={0} max={2000} onChange={(radius) => set({ radius })} />
      </div>
      <ColorField label="Fill" value={layer.fill} palette={palette} allowNone onChange={(fill) => set({ fill })} />
      <ColorField label="Outline" value={layer.stroke?.color} palette={palette} allowNone
        onChange={(color) => set({ stroke: color ? { color, width: layer.stroke?.width ?? 2 } : undefined })} />
      {layer.stroke && (
        <NumberField label="Outline width" value={layer.stroke.width} min={0} max={100}
          onChange={(width) => set({ stroke: { color: layer.stroke!.color, width } })} />
      )}
    </div>
  )
}
