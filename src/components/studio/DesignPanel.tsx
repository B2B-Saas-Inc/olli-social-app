import { Image as ImageIcon, Loader2, Minus, Circle, Redo2, Square, Type, Undo2 } from 'lucide-react'
import type { LucideIcon } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Slider } from '@/components/ui/slider'
import { MAX_LAYERS, updateLayer } from '@/lib/studio/edit'
import type { NewLayerKind } from '@/lib/studio/edit'
import { PALETTE_KEYS } from '@/lib/studio/types'
import type { ImageLayer, Palette, StudioDefinition, StudioLayer } from '@/lib/studio/types'
import { CanvasSection } from './CanvasSection'
import { FONT_OPTIONS } from './fontOptions'
import { Choice, PALETTE_LABELS, Section } from './DesignControls'
import { SafeAreaSection } from './FeedBindingControls'
import { LayerInspector } from './LayerInspector'
import { LayerList } from './LayerList'

interface DesignPanelProps {
  definition: StudioDefinition
  /** The key joins quick edits of one kind into one undo step. */
  onChange: (definition: StudioDefinition, key?: string) => void
  /** The palette the canvas is drawn with: the brand kit's when it is switched on. */
  shownPalette: Palette
  usingBrandKit: boolean
  selectedLayerId: string | null
  onSelectLayer: (id: string | null) => void
  sourceOpacity: number
  onSourceOpacity: (opacity: number) => void
  hasSource: boolean
  onPickLayerImage: (layer: ImageLayer) => void
  onAddLayer: (kind: NewLayerKind) => void
  onDuplicateLayer: (id: string) => void
  onDeleteLayer: (id: string) => void
  /** False when this size cannot change shape: only the main design's canvas size is editable. */
  canvasSizeEditable: boolean
  canUndo: boolean
  canRedo: boolean
  onUndo: () => void
  onRedo: () => void
  dirty: boolean
  saving: boolean
  onSave: () => void
  onDiscard: () => void
}

const ADD: { kind: NewLayerKind; label: string; icon: LucideIcon }[] = [
  { kind: 'text', label: 'Text', icon: Type },
  { kind: 'image', label: 'Image', icon: ImageIcon },
  { kind: 'rect', label: 'Box', icon: Square },
  { kind: 'ellipse', label: 'Circle', icon: Circle },
  { kind: 'line', label: 'Line', icon: Minus },
]

/** Changes the template itself: colours, fonts, the canvas and every layer. */
export function DesignPanel(props: DesignPanelProps) {
  const { definition, onChange, shownPalette, usingBrandKit, selectedLayerId, onSelectLayer } = props
  const selected = definition.layers.find((l) => l.id === selectedLayerId) ?? null
  const change = (id: string, patch: (layer: StudioLayer) => StudioLayer, key?: string) =>
    onChange(updateLayer(definition, id, patch), key)
  const full = definition.layers.length >= MAX_LAYERS

  return (
    <div className="space-y-4">
      <div className="flex gap-2">
        <Button className="flex-1" onClick={props.onSave} disabled={!props.dirty || props.saving}>
          {props.saving && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
          Save design
        </Button>
        <Button variant="outline" size="icon" aria-label="Undo" title="Undo (Cmd/Ctrl+Z)" onClick={props.onUndo}
          disabled={!props.canUndo || props.saving}><Undo2 className="h-4 w-4" /></Button>
        <Button variant="outline" size="icon" aria-label="Redo" title="Redo (Shift+Cmd/Ctrl+Z)" onClick={props.onRedo}
          disabled={!props.canRedo || props.saving}><Redo2 className="h-4 w-4" /></Button>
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

      <Section title="Layers">
        <div role="group" aria-label="Add a layer" className="grid grid-cols-5 gap-1">
          {ADD.map(({ kind, label, icon: Icon }) => (
            <Button key={kind} type="button" variant="outline" size="sm" disabled={full}
              className="h-auto flex-col gap-1 px-1 py-2 text-xs" onClick={() => props.onAddLayer(kind)}>
              <Icon className="h-4 w-4" /> {label}
            </Button>
          ))}
        </div>
        {full && <p className="text-xs text-muted-foreground">A design can have {MAX_LAYERS} layers. Delete one to add another.</p>}
        <LayerList definition={definition} selectedLayerId={selectedLayerId} onSelectLayer={onSelectLayer} onChange={onChange} />
        <p className="text-xs text-muted-foreground">Front first. Drag the grip to reorder.</p>
      </Section>

      {selected ? (
        <LayerInspector
          key={selected.id}
          layer={selected}
          palette={shownPalette}
          definition={definition}
          onChange={onChange}
          change={(patch, key) => change(selected.id, patch, key)}
          onDuplicate={() => props.onDuplicateLayer(selected.id)}
          onDelete={() => props.onDeleteLayer(selected.id)}
          canDuplicate={!full}
          onPickImage={props.onPickLayerImage}
        />
      ) : (
        <p className="rounded-md border border-dashed px-3 py-4 text-sm text-muted-foreground">
          Nothing selected. Click a layer on the canvas or in the list to edit it, or add a Text, Image or shape above.
          With the canvas focused, arrow keys nudge a layer and Delete removes it.
        </p>
      )}

      <CanvasSection definition={definition} palette={shownPalette} onChange={onChange} sizeEditable={props.canvasSizeEditable} />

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
                  onChange={(e) => onChange({ ...definition, palette: { ...definition.palette, [key]: e.target.value.toUpperCase() } }, `palette:${key}`)}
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

      <SafeAreaSection definition={definition} onChange={(next) => onChange(next, 'safe-area')} />
    </div>
  )
}
