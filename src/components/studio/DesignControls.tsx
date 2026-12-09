// Small inputs the design editor is built from.
import { useEffect, useState } from 'react'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { cn } from '@/lib/utils'
import { resolveColor } from '@/lib/studio/style'
import { PALETTE_KEYS } from '@/lib/studio/types'
import type { Palette } from '@/lib/studio/types'

export const PALETTE_LABELS: Record<(typeof PALETTE_KEYS)[number], string> = {
  primary: 'Primary', secondary: 'Secondary', accent: 'Accent', text: 'Text', background: 'Background',
}

interface NumberFieldProps {
  label: string
  value: number
  onChange: (value: number) => void
  min?: number
  max?: number
  step?: number
}

/** A number that is only applied once it parses, so typing "-" or "1." does not jump. */
export function NumberField({ label, value, onChange, min, max, step = 1 }: NumberFieldProps) {
  const [text, setText] = useState(String(value))
  useEffect(() => setText(String(value)), [value])

  return (
    <label className="block space-y-1">
      <span className="text-xs text-muted-foreground">{label}</span>
      <Input
        type="number"
        inputMode="decimal"
        value={text}
        min={min}
        max={max}
        step={step}
        className="h-8 px-2 text-sm"
        onChange={(e) => {
          setText(e.target.value)
          const n = Number(e.target.value)
          if (e.target.value.trim() !== '' && Number.isFinite(n)) {
            onChange(Math.min(max ?? Infinity, Math.max(min ?? -Infinity, n)))
          }
        }}
        onBlur={() => setText(String(value))}
      />
    </label>
  )
}

interface ChoiceProps<T extends string> {
  label: string
  value: T
  options: { value: T; label: string }[]
  onChange: (value: T) => void
  className?: string
}

export function Choice<T extends string>({ label, value, options, onChange, className }: ChoiceProps<T>) {
  return (
    <div className={cn('space-y-1', className)}>
      <span className="text-xs text-muted-foreground">{label}</span>
      <Select value={value} onValueChange={(v) => onChange(v as T)}>
        <SelectTrigger className="h-8 px-2 text-sm" aria-label={label}>
          <SelectValue />
        </SelectTrigger>
        <SelectContent>
          {options.map((o) => (
            <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>
          ))}
        </SelectContent>
      </Select>
    </div>
  )
}

interface ColorFieldProps {
  label: string
  /** A palette token, a hex colour, or undefined for none. */
  value: string | undefined
  palette: Palette
  onChange: (value: string | undefined) => void
  allowNone?: boolean
}

/**
 * Picks a colour from the template's palette, so it follows "Use my brand",
 * or a fixed custom colour that never changes.
 */
export function ColorField({ label, value, palette, onChange, allowNone }: ColorFieldProps) {
  const custom = value && !value.startsWith('palette.') ? value : null
  const shown = resolveColor(value, palette)

  return (
    <div className="space-y-1">
      <span className="text-xs text-muted-foreground">{label}</span>
      <div className="flex flex-wrap items-center gap-1.5">
        {PALETTE_KEYS.map((key) => (
          <button
            key={key}
            type="button"
            title={`${PALETTE_LABELS[key]} (follows the palette)`}
            aria-label={`${label}: ${PALETTE_LABELS[key]}`}
            aria-pressed={value === `palette.${key}`}
            onClick={() => onChange(`palette.${key}`)}
            className={cn(
              'h-6 w-6 rounded-full border shadow-sm',
              value === `palette.${key}` && 'ring-2 ring-primary ring-offset-1',
            )}
            style={{ backgroundColor: palette[key] }}
          />
        ))}
        <label
          title="A fixed colour"
          className={cn(
            'relative flex h-6 items-center gap-1 rounded-full border px-2 text-xs',
            custom && 'ring-2 ring-primary ring-offset-1',
          )}
        >
          <span className="h-3 w-3 rounded-full border" style={{ backgroundColor: custom ?? shown ?? 'transparent' }} />
          Custom
          <input
            type="color"
            className="absolute inset-0 cursor-pointer opacity-0"
            aria-label={`${label}: custom colour`}
            value={(custom ?? shown ?? '#000000').slice(0, 7)}
            onChange={(e) => onChange(e.target.value.toUpperCase())}
          />
        </label>
        {allowNone && (
          <button
            type="button"
            onClick={() => onChange(undefined)}
            aria-pressed={!value}
            className={cn('h-6 rounded-full border px-2 text-xs', !value && 'ring-2 ring-primary ring-offset-1')}
          >
            None
          </button>
        )}
      </div>
    </div>
  )
}

export function Section({ title, children, action }: { title: string; children: React.ReactNode; action?: React.ReactNode }) {
  return (
    <section className="space-y-3 border-b pb-4 last:border-b-0">
      <div className="flex items-center justify-between">
        <Label className="text-sm font-semibold">{title}</Label>
        {action}
      </div>
      {children}
    </section>
  )
}
