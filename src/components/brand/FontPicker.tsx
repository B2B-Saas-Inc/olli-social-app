import { useId, useMemo, useRef, useState } from 'react'
import { Check, ChevronsUpDown, Search } from 'lucide-react'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { FONT_CATEGORIES, pickerOptions, type GoogleFont, type PickerOption, type UploadedFont } from '@/lib/brandFonts'
import { cn } from '@/lib/utils'

interface FontPickerProps {
  label: string
  value: string
  uploads: UploadedFont[]
  /** The Google Fonts catalog; undefined while it loads. */
  catalog: GoogleFont[] | undefined
  onChange: (family: string) => void
}

const CATEGORY_LABEL = Object.fromEntries(FONT_CATEGORIES.map((c) => [c.value, c.label]))

/**
 * A searchable list of every font the brand kit can use: the workspace's own
 * uploads first, then the Google Fonts catalog. Type to narrow it, arrow keys
 * to move, Enter to choose.
 */
export function FontPicker({ label, value, uploads, catalog, onChange }: FontPickerProps) {
  const [open, setOpen] = useState(false)
  const [query, setQuery] = useState('')
  const [active, setActive] = useState(0)
  const listRef = useRef<HTMLUListElement>(null)
  const id = useId()

  const options = useMemo(() => pickerOptions(query, uploads, catalog ?? []), [query, uploads, catalog])
  const firstGoogle = options.findIndex((o) => o.source === 'google')

  const choose = (option: PickerOption) => {
    onChange(option.family)
    setOpen(false)
  }

  const move = (to: number) => {
    const next = Math.max(0, Math.min(options.length - 1, to))
    setActive(next)
    listRef.current?.querySelector(`[data-index="${next}"]`)?.scrollIntoView({ block: 'nearest' })
  }

  const onKeyDown = (event: React.KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'ArrowDown') { event.preventDefault(); move(active + 1) }
    else if (event.key === 'ArrowUp') { event.preventDefault(); move(active - 1) }
    else if (event.key === 'Home') { event.preventDefault(); move(0) }
    else if (event.key === 'End') { event.preventDefault(); move(options.length - 1) }
    else if (event.key === 'Enter' && options[active]) { event.preventDefault(); choose(options[active]) }
  }

  return (
    <div className="space-y-1">
      <span className="text-xs text-muted-foreground" aria-hidden>{label}</span>
      <Popover
        open={open}
        onOpenChange={(next) => {
          setOpen(next)
          if (next) { setQuery(''); setActive(0) }
        }}
      >
        <PopoverTrigger asChild>
          <button
            type="button"
            aria-label={`${label}: ${value}`}
            className={cn(
              'flex h-9 w-full items-center justify-between gap-2 rounded-md border border-input bg-background px-3 text-left text-sm',
              'focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2',
            )}
          >
            <span className="truncate">{value}</span>
            <ChevronsUpDown className="h-4 w-4 shrink-0 text-muted-foreground" aria-hidden />
          </button>
        </PopoverTrigger>
        <PopoverContent align="start" className="w-[min(22rem,calc(100vw-2rem))] p-0">
          <div className="flex items-center gap-2 border-b px-3">
            <Search className="h-4 w-4 shrink-0 text-muted-foreground" aria-hidden />
            <input
              autoFocus
              role="combobox"
              aria-expanded
              aria-controls={`${id}-list`}
              aria-activedescendant={options[active] ? `${id}-option-${active}` : undefined}
              aria-label={`Search fonts for ${label.toLowerCase()}`}
              value={query}
              onChange={(e) => { setQuery(e.target.value); setActive(0) }}
              onKeyDown={onKeyDown}
              placeholder="Search fonts"
              className="h-10 w-full bg-transparent text-sm outline-none placeholder:text-muted-foreground"
            />
          </div>
          <ul ref={listRef} id={`${id}-list`} role="listbox" aria-label={label} className="max-h-72 overflow-y-auto py-1">
            {options.map((option, index) => (
              <li key={`${option.source}-${option.family}`} role="presentation">
                {index === 0 && option.source === 'upload' && <GroupHeading>Your uploads</GroupHeading>}
                {index === firstGoogle && <GroupHeading>Google Fonts</GroupHeading>}
                <div
                  id={`${id}-option-${index}`}
                  data-index={index}
                  role="option"
                  aria-selected={option.family === value}
                  onMouseEnter={() => setActive(index)}
                  onMouseDown={(e) => e.preventDefault()}
                  onClick={() => choose(option)}
                  className={cn(
                    'mx-1 flex cursor-pointer items-center gap-2 rounded-sm px-2 py-1.5 text-sm',
                    index === active && 'bg-accent text-accent-foreground',
                  )}
                >
                  <Check className={cn('h-4 w-4 shrink-0', option.family === value ? 'opacity-100' : 'opacity-0')} aria-hidden />
                  <span className="flex-1 truncate">{option.family}</span>
                  <span className="text-xs text-muted-foreground">{CATEGORY_LABEL[option.category] ?? option.category}</span>
                </div>
              </li>
            ))}
          </ul>
          {options.length === 0 && (
            <p className="px-3 pb-3 text-sm text-muted-foreground" role="status">
              {catalog ? `No font called “${query.trim()}”. Check the spelling, or upload it below.` : 'Loading Google Fonts…'}
            </p>
          )}
          {!catalog && options.length > 0 && (
            <p className="border-t px-3 py-2 text-xs text-muted-foreground" role="status">Loading Google Fonts…</p>
          )}
        </PopoverContent>
      </Popover>
    </div>
  )
}

function GroupHeading({ children }: { children: React.ReactNode }) {
  return <p className="px-3 pb-1 pt-2 text-xs font-medium text-muted-foreground">{children}</p>
}
