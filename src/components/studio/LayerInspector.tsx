import { ArrowDown, ArrowUp, Copy, Trash2 } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Switch } from '@/components/ui/switch'
import { Textarea } from '@/components/ui/textarea'
import { layerTitle, restack, setLayerEditable } from '@/lib/studio/edit'
import type { ImageLayer, Palette, ShapeLayer, StudioDefinition, StudioLayer, TextLayer, TextStyle } from '@/lib/studio/types'
import { FONT_OPTIONS } from './fontOptions'
import { Choice, ColorField, NumberField, Section } from './DesignControls'
import { FeedBindingControls, FitControls } from './FeedBindingControls'

type Change = (patch: (layer: StudioLayer) => StudioLayer, key?: string) => void

interface InspectorProps {
  layer: StudioLayer
  palette: Palette
  definition: StudioDefinition
  /** The key joins quick edits of one kind into one undo step. */
  onChange: (definition: StudioDefinition, key?: string) => void
  change: Change
  onDuplicate: () => void
  onDelete: () => void
  canDuplicate: boolean
  onPickImage: (layer: ImageLayer) => void
}

/** The selected layer's name, place and look. */
export function LayerInspector({
  layer, palette, definition, onChange, change, onDuplicate, onDelete, canDuplicate, onPickImage,
}: InspectorProps) {
  const set = <K extends keyof StudioLayer>(key: K, value: StudioLayer[K]) =>
    change((l) => ({ ...l, [key]: value }) as StudioLayer, `${layer.id}:${key}`)
  // Sliders and switches inside the shared controls send whole definitions; join their quick edits.
  const shared = (next: StudioDefinition) => onChange(next, `${layer.id}:more`)

  return (
    <Section
      title={`Selected: ${layerTitle(layer)}`}
      action={
        <div className="flex gap-1">
          <Button variant="ghost" size="icon" className="h-7 w-7" aria-label="Bring forward"
            onClick={() => onChange(restack(definition, layer.id, 1))}><ArrowUp className="h-4 w-4" /></Button>
          <Button variant="ghost" size="icon" className="h-7 w-7" aria-label="Send backward"
            onClick={() => onChange(restack(definition, layer.id, -1))}><ArrowDown className="h-4 w-4" /></Button>
          <Button variant="ghost" size="icon" className="h-7 w-7" aria-label="Duplicate layer" title="Duplicate (Cmd/Ctrl+D)"
            disabled={!canDuplicate} onClick={onDuplicate}><Copy className="h-4 w-4" /></Button>
          <Button variant="ghost" size="icon" className="h-7 w-7 text-destructive" aria-label="Delete layer" title="Delete"
            onClick={onDelete}><Trash2 className="h-4 w-4" /></Button>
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
          <FeedBindingControls layer={layer} definition={definition} onChange={shared} />
          <FitControls layer={layer} definition={definition} onChange={shared} />
        </>
      )}

      {layer.type === 'text' && <TextControls layer={layer} palette={palette} change={change} />}
      {layer.type === 'image' && <ImageControls layer={layer} change={change} onPickImage={onPickImage} />}
      {layer.type === 'shape' && <ShapeControls layer={layer} palette={palette} change={change} />}
    </Section>
  )
}

function TextControls({ layer, palette, change }: { layer: TextLayer; palette: Palette; change: Change }) {
  const style = (patch: Partial<TextStyle>) =>
    change((l) => ({ ...(l as TextLayer), style: { ...(l as TextLayer).style, ...patch } }), `${layer.id}:style:${Object.keys(patch).join()}`)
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
          onChange={(e) => change((l) => ({ ...(l as TextLayer), text: e.target.value }), `${layer.id}:text`)} />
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

function ImageControls({ layer, change, onPickImage }: { layer: ImageLayer; change: Change; onPickImage: (layer: ImageLayer) => void }) {
  const set = (patch: Partial<ImageLayer>) => change((l) => ({ ...(l as ImageLayer), ...patch }), `${layer.id}:image:${Object.keys(patch).join()}`)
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

function ShapeControls({ layer, palette, change }: { layer: ShapeLayer; palette: Palette; change: Change }) {
  const set = (patch: Partial<ShapeLayer>) => change((l) => ({ ...(l as ShapeLayer), ...patch }), `${layer.id}:shape:${Object.keys(patch).join()}`)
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

