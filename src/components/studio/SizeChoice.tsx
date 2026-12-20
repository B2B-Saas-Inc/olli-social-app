import { STACK_SIZES } from '@/lib/studio/sizes'
import type { StackSize } from '@/lib/studio/sizes'
import { cn } from '@/lib/utils'

interface SizeChoiceProps {
  value: StackSize['key']
  onChange: (key: StackSize['key']) => void
  /** Names the group for screen readers, and for the radios' shared name. */
  label: string
  disabled?: boolean
}

/** The four standard post shapes as a row of radio cards, each drawn to scale. */
export function SizeChoice({ value, onChange, label, disabled }: SizeChoiceProps) {
  const name = `size-${label.replace(/\W+/g, '-').toLowerCase()}`
  return (
    <fieldset disabled={disabled} className="min-w-0">
      <legend className="mb-1.5 text-sm font-medium">{label}</legend>
      <div className="grid grid-cols-4 gap-2">
        {STACK_SIZES.map((size) => {
          const selected = size.key === value
          const scale = 28 / Math.max(size.width, size.height)
          return (
            <label
              key={size.key}
              className={cn(
                'flex min-w-0 cursor-pointer flex-col items-center gap-1.5 rounded-md border px-1 py-2.5 text-center text-xs transition-colors',
                'focus-within:ring-2 focus-within:ring-ring focus-within:ring-offset-1',
                selected ? 'border-primary bg-primary/5 text-foreground' : 'border-border text-muted-foreground hover:bg-muted/60',
                disabled && 'cursor-not-allowed opacity-60',
              )}
            >
              <input
                type="radio"
                name={name}
                value={size.key}
                checked={selected}
                onChange={() => onChange(size.key)}
                className="sr-only"
              />
              <span className="flex h-7 items-center" aria-hidden="true">
                <span
                  className={cn('block rounded-[3px] border-2', selected ? 'border-primary bg-primary/15' : 'border-muted-foreground/50')}
                  style={{ width: Math.round(size.width * scale), height: Math.round(size.height * scale) }}
                />
              </span>
              <span className="font-medium leading-none">{size.label}</span>
              <span className="leading-none tabular-nums">{size.key}</span>
            </label>
          )
        })}
      </div>
    </fieldset>
  )
}
