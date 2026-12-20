import { closestCenter, DndContext, KeyboardSensor, PointerSensor, useSensor, useSensors } from '@dnd-kit/core'
import type { DragEndEvent } from '@dnd-kit/core'
import { SortableContext, sortableKeyboardCoordinates, useSortable, verticalListSortingStrategy } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'
import { GripVertical, ImageIcon, Shapes, Type } from 'lucide-react'
import { cn } from '@/lib/utils'
import { hasTokens } from '@/lib/studio/feed'
import { layerTitle, reorderLayer } from '@/lib/studio/edit'
import type { StudioDefinition, StudioLayer } from '@/lib/studio/types'

const LAYER_ICONS = { text: Type, image: ImageIcon, shape: Shapes }

interface LayerListProps {
  definition: StudioDefinition
  selectedLayerId: string | null
  onSelectLayer: (id: string | null) => void
  onChange: (definition: StudioDefinition) => void
}

/** The layers, front first. Drag the grip to reorder; the arrows beside "Selected" do the same from the keyboard. */
export function LayerList({ definition, selectedLayerId, onSelectLayer, onChange }: LayerListProps) {
  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 4 } }),
    useSensor(KeyboardSensor, { coordinateGetter: sortableKeyboardCoordinates }),
  )
  const top = [...definition.layers].reverse()
  const ids = top.map((l) => l.id)

  function onDragEnd({ active, over }: DragEndEvent) {
    if (!over || active.id === over.id) return
    const position = ids.indexOf(String(over.id))
    if (position < 0) return
    onChange(reorderLayer(definition, String(active.id), definition.layers.length - 1 - position))
  }

  if (top.length === 0) return <p className="text-sm text-muted-foreground">No layers yet. Add one above.</p>

  return (
    <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={onDragEnd}>
      <SortableContext items={ids} strategy={verticalListSortingStrategy}>
        <ul className="max-h-56 space-y-1 overflow-y-auto" aria-label="Layers, front first">
          {top.map((layer) => (
            <LayerRow key={layer.id} layer={layer} selected={layer.id === selectedLayerId} onSelect={() => onSelectLayer(layer.id)} />
          ))}
        </ul>
      </SortableContext>
    </DndContext>
  )
}

function LayerRow({ layer, selected, onSelect }: { layer: StudioLayer; selected: boolean; onSelect: () => void }) {
  const sortable = useSortable({ id: layer.id })
  const Icon = LAYER_ICONS[layer.type]
  const field = layer.type !== 'shape' && layer.field
  const title = layerTitle(layer)

  return (
    <li
      ref={sortable.setNodeRef}
      style={{ transform: CSS.Translate.toString(sortable.transform), transition: sortable.transition }}
      className={cn('flex items-center rounded-md hover:bg-accent', selected && 'bg-accent', sortable.isDragging && 'relative z-10 shadow-md')}
    >
      <button
        type="button"
        ref={sortable.setActivatorNodeRef}
        {...sortable.attributes}
        {...sortable.listeners}
        aria-label={`Reorder ${title}. Press space, then the arrow keys.`}
        className="flex h-8 w-6 shrink-0 cursor-grab touch-none items-center justify-center rounded-md text-muted-foreground focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
      >
        <GripVertical className="h-4 w-4" />
      </button>
      <button
        type="button"
        onClick={onSelect}
        aria-pressed={selected}
        className={cn(
          'flex min-w-0 flex-1 items-center gap-2 rounded-md py-1.5 pr-2 text-left text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
          selected && 'font-medium',
        )}
      >
        <Icon className="h-4 w-4 shrink-0 text-muted-foreground" />
        <span className="min-w-0 flex-1 truncate">{title}</span>
        {layer.type !== 'shape' && hasTokens(layer.bind) && (
          <span className="rounded bg-orange-100 px-1.5 text-[10px] font-medium text-orange-800">feed</span>
        )}
        {field && <span className="rounded bg-primary/10 px-1.5 text-[10px] font-medium text-primary">fill in</span>}
      </button>
    </li>
  )
}
