import { Plus, X } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { setCanvas } from '@/lib/studio/edit'
import type { Palette, StudioBackground, StudioDefinition } from '@/lib/studio/types'
import { Choice, ColorField, NumberField, Section } from './DesignControls'

interface CanvasSectionProps {
  definition: StudioDefinition
  palette: Palette
  onChange: (definition: StudioDefinition, key?: string) => void
  /** Only the main design's size can change: the other sizes keep their standard shape. */
  sizeEditable: boolean
}

/** The size of the post and what is behind the layers. */
export function CanvasSection({ definition, palette, onChange, sizeEditable }: CanvasSectionProps) {
  const { width, height, background } = definition.canvas
  const setBackground = (next: StudioBackground, key = 'canvas:background') => onChange(setCanvas(definition, { background: next }), key)

  const switchTo = (type: 'solid' | 'gradient') => {
    if (type === background.type) return
    if (type === 'gradient') {
      const first = background.type === 'solid' ? background.color : 'palette.background'
      setBackground({ type: 'gradient', colors: [first, 'palette.primary'], angle: 180 }, 'canvas:type')
    } else {
      setBackground({ type: 'solid', color: background.type === 'gradient' ? background.colors[0] ?? 'palette.background' : 'palette.background' }, 'canvas:type')
    }
  }

  return (
    <Section title="Canvas">
      <div className="grid grid-cols-2 gap-2">
        <NumberField label="Width" value={width} min={200} max={4000}
          onChange={(v) => sizeEditable && onChange(setCanvas(definition, { width: v }), 'canvas:width')} />
        <NumberField label="Height" value={height} min={200} max={4000}
          onChange={(v) => sizeEditable && onChange(setCanvas(definition, { height: v }), 'canvas:height')} />
      </div>
      {!sizeEditable && (
        <p className="text-xs text-muted-foreground">
          This size keeps its standard shape. Switch to the main design to change the canvas size.
        </p>
      )}
      <Choice label="Background" value={background.type}
        options={[{ value: 'solid', label: 'One colour' }, { value: 'gradient', label: 'Gradient' }]} onChange={switchTo} />

      {background.type === 'solid' ? (
        <ColorField label="Background colour" value={background.color} palette={palette}
          onChange={(color) => setBackground({ type: 'solid', color: color ?? 'palette.background' })} />
      ) : (
        <div className="space-y-3">
          {background.colors.map((color, i) => (
            <div key={i} className="flex items-end gap-2">
              <div className="min-w-0 flex-1">
                <ColorField label={`Colour ${i + 1}`} value={color} palette={palette}
                  onChange={(next) => setBackground({ ...background, colors: background.colors.map((c, j) => (j === i ? next ?? c : c)) }, `canvas:color${i}`)} />
              </div>
              {background.colors.length > 2 && (
                <Button type="button" variant="ghost" size="icon" className="h-7 w-7 shrink-0" aria-label={`Remove colour ${i + 1}`}
                  onClick={() => setBackground({ ...background, colors: background.colors.filter((_, j) => j !== i) })}>
                  <X className="h-4 w-4" />
                </Button>
              )}
            </div>
          ))}
          {background.colors.length < 3 && (
            <Button type="button" variant="outline" size="sm"
              onClick={() => setBackground({ ...background, colors: [...background.colors, 'palette.accent'] })}>
              <Plus className="mr-1 h-4 w-4" /> Add a colour
            </Button>
          )}
          <div className="w-24">
            <NumberField label="Angle (degrees)" value={background.angle} min={0} max={360}
              onChange={(angle) => setBackground({ ...background, angle }, 'canvas:angle')} />
          </div>
        </div>
      )}
    </Section>
  )
}
