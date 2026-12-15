import { useRef, type KeyboardEvent, type ReactNode } from 'react'
import { cn } from '@/lib/utils'

interface BioChoiceGroupProps<T extends string> {
  label: string
  value: T
  options: { value: T; disabled?: boolean; title?: string; node: ReactNode; name: string }[]
  onChange: (value: T) => void
  className?: string
  optionClassName?: string
}

/**
 * One choice from several, as a radio group: one tab stop, the arrow keys move
 * the choice, the name of each option is read out.
 */
export function BioChoiceGroup<T extends string>({ label, value, options, onChange, className, optionClassName }: BioChoiceGroupProps<T>) {
  const refs = useRef<(HTMLButtonElement | null)[]>([])
  const enabled = options.filter((option) => !option.disabled)

  const move = (event: KeyboardEvent, from: number) => {
    const forward = event.key === 'ArrowRight' || event.key === 'ArrowDown'
    const back = event.key === 'ArrowLeft' || event.key === 'ArrowUp'
    if (!forward && !back) return
    event.preventDefault()
    const current = enabled.findIndex((option) => option.value === options[from]?.value)
    const next = enabled[(current + (forward ? 1 : enabled.length - 1)) % enabled.length]
    if (!next) return
    onChange(next.value)
    refs.current[options.findIndex((option) => option.value === next.value)]?.focus()
  }

  return (
    <div role="radiogroup" aria-label={label} className={className}>
      {options.map((option, i) => (
        <button
          key={option.value}
          ref={(element) => { refs.current[i] = element }}
          type="button"
          role="radio"
          aria-checked={value === option.value}
          aria-label={option.name}
          title={option.title}
          disabled={option.disabled}
          tabIndex={value === option.value || (!options.some((o) => o.value === value) && i === 0) ? 0 : -1}
          onClick={() => onChange(option.value)}
          onKeyDown={(event) => move(event, i)}
          className={cn(
            'text-left text-xs font-medium focus-visible:outline focus-visible:outline-2 focus-visible:outline-primary disabled:cursor-not-allowed disabled:opacity-50',
            value === option.value ? 'border-primary' : 'border-border',
            optionClassName,
          )}
        >
          {option.node}
        </button>
      ))}
    </div>
  )
}
