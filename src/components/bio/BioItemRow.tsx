import { useEffect, useRef, useState } from 'react'
import { useSortable } from '@dnd-kit/sortable'
import { CSS } from '@dnd-kit/utilities'
import { CalendarClock, ChevronDown, GripVertical, Loader2, Star, Trash2 } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { cn } from '@/lib/utils'
import {
  BIO_NETWORKS, fromLocalInput, scheduleState, toLocalInput, type BioItem, type BioItemInput, type BioPage,
} from '@/lib/bioPages'

interface BioItemRowProps {
  item: BioItem
  limits: BioPage['limits']
  saving: boolean
  readOnly?: boolean
  onSave: (input: BioItemInput) => void
  onRemove: () => void
  /** A request to open this row (a click on it in the preview). n changes with every request. */
  reveal?: { id: string; n: number } | null
}

/** One link, heading or profile icon: drag to move, switch to hide, open to edit. */
export function BioItemRow({ item, limits, saving, readOnly, onSave, onRemove, reveal }: BioItemRowProps) {
  const sortable = useSortable({ id: item.id })
  const [open, setOpen] = useState(false)
  const row = useRef<HTMLLIElement | null>(null)
  const toggle = useRef<HTMLButtonElement | null>(null)
  const [title, setTitle] = useState(item.title)
  const [url, setUrl] = useState(item.url ?? '')
  const [starts, setStarts] = useState(toLocalInput(item.starts_at))
  const [ends, setEnds] = useState(toLocalInput(item.ends_at))
  const state = scheduleState(item)
  const heading = item.kind === 'header'
  const label = item.kind === 'social' ? BIO_NETWORKS[item.network ?? ''] ?? item.network : item.title

  useEffect(() => {
    if (!reveal || reveal.id !== item.id) return
    setOpen(true)
    const calm = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
    row.current?.scrollIntoView({ block: 'nearest', behavior: calm ? 'auto' : 'smooth' })
    toggle.current?.focus({ preventScroll: true })
  }, [reveal, item.id])

  const changed =
    title !== item.title || url !== (item.url ?? '') || starts !== toLocalInput(item.starts_at) || ends !== toLocalInput(item.ends_at)

  const save = () => {
    const input: BioItemInput = { title, url: heading ? undefined : url }
    if (starts !== toLocalInput(item.starts_at)) input.starts_at = fromLocalInput(starts)
    if (ends !== toLocalInput(item.ends_at)) input.ends_at = fromLocalInput(ends)
    onSave(input)
  }

  return (
    <li
      ref={(element) => { row.current = element; sortable.setNodeRef(element) }}
      style={{ transform: CSS.Transform.toString(sortable.transform), transition: sortable.transition }}
      className={cn(
        'rounded-lg border border-border bg-white',
        sortable.isDragging && 'relative z-10 shadow-lg',
        heading && 'bg-muted/40',
      )}
    >
      <div className="flex items-center gap-2 p-2 pr-3">
        <button
          type="button"
          ref={sortable.setActivatorNodeRef}
          {...sortable.attributes}
          {...sortable.listeners}
          className="flex h-9 w-7 shrink-0 cursor-grab touch-none items-center justify-center rounded text-muted-foreground hover:text-foreground focus-visible:outline focus-visible:outline-2 focus-visible:outline-primary"
          aria-label={`Move ${label}. Press space, then the arrow keys.`}
        >
          <GripVertical className="h-4 w-4" />
        </button>
        <button
          type="button"
          ref={toggle}
          onClick={() => setOpen((v) => !v)}
          aria-expanded={open}
          className="flex min-w-0 flex-1 items-center gap-2 rounded px-1 py-1 text-left focus-visible:outline focus-visible:outline-2 focus-visible:outline-primary"
        >
          <span className="min-w-0 flex-1">
            <span className={cn('block truncate text-sm', heading ? 'font-semibold uppercase tracking-wide text-muted-foreground' : 'font-medium')}>
              {label || 'Untitled'}
            </span>
            {!heading && item.url && <span className="block truncate text-xs text-muted-foreground">{item.url}</span>}
          </span>
          {item.highlighted && <Star className="h-3.5 w-3.5 shrink-0 fill-amber-400 text-amber-500" aria-label="Highlighted" />}
          {state === 'upcoming' && <Badge variant="outline" className="shrink-0"><CalendarClock className="mr-1 h-3 w-3" />Starts soon</Badge>}
          {state === 'ended' && <Badge variant="secondary" className="shrink-0">Ended</Badge>}
          {item.disabled_reason === 'web_risk' && <Badge variant="destructive" className="shrink-0">Turned off: unsafe site</Badge>}
          <ChevronDown className={cn('h-4 w-4 shrink-0 text-muted-foreground transition-transform', open && 'rotate-180')} />
        </button>
        <Switch
          checked={item.enabled}
          disabled={saving || readOnly || item.disabled_reason === 'web_risk'}
          onCheckedChange={(enabled) => onSave({ enabled })}
          aria-label={item.enabled ? `Hide ${label}` : `Show ${label}`}
        />
      </div>
      {open && (
        <div className="space-y-3 border-t border-border p-3">
          <div className="grid gap-3 sm:grid-cols-2">
            {item.kind !== 'social' && (
              <div className="space-y-1.5">
                <Label htmlFor={`title-${item.id}`}>{heading ? 'Heading' : 'Title'}</Label>
                <Input id={`title-${item.id}`} value={title} maxLength={100} readOnly={readOnly} onChange={(e) => setTitle(e.target.value)} />
              </div>
            )}
            {!heading && (
              <div className={cn('space-y-1.5', item.kind === 'social' && 'sm:col-span-2')}>
                <Label htmlFor={`url-${item.id}`}>{item.network === 'email' ? 'Email link' : 'Address'}</Label>
                <Input id={`url-${item.id}`} value={url} inputMode="url" readOnly={readOnly} onChange={(e) => setUrl(e.target.value)} />
              </div>
            )}
          </div>
          {!heading && item.kind === 'link' && (
            <div className="space-y-3">
              <label className="flex items-center gap-2 text-sm">
                <Switch checked={item.highlighted} disabled={saving || readOnly} onCheckedChange={(highlighted) => onSave({ highlighted })} />
                Make this stand out
              </label>
              <fieldset className="space-y-2" disabled={!limits.scheduling || readOnly}>
                <legend className="text-sm font-medium">Schedule</legend>
                <div className="grid gap-3 sm:grid-cols-2">
                  <div className="space-y-1.5">
                    <Label htmlFor={`starts-${item.id}`} className="text-xs text-muted-foreground">Show from</Label>
                    <Input id={`starts-${item.id}`} type="datetime-local" value={starts} onChange={(e) => setStarts(e.target.value)} />
                  </div>
                  <div className="space-y-1.5">
                    <Label htmlFor={`ends-${item.id}`} className="text-xs text-muted-foreground">Hide after</Label>
                    <Input id={`ends-${item.id}`} type="datetime-local" value={ends} onChange={(e) => setEnds(e.target.value)} />
                  </div>
                </div>
                {!limits.scheduling && (
                  <p className="text-xs text-muted-foreground">Scheduled and expiring links are part of the Team plan.</p>
                )}
              </fieldset>
            </div>
          )}
          {!readOnly && (
          <div className="flex items-center justify-between gap-2">
            <Button type="button" variant="ghost" size="sm" onClick={onRemove} className="text-destructive hover:text-destructive">
              <Trash2 className="mr-1.5 h-4 w-4" />Remove
            </Button>
            <Button type="button" size="sm" disabled={!changed || saving} onClick={save}>
              {saving && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}Save changes
            </Button>
          </div>
          )}
        </div>
      )}
    </li>
  )
}
