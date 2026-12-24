import { ChevronDown, SpellCheck } from 'lucide-react'
import { ClicheToggle } from '@/components/compose/ClicheToggle'
import { WritingCheckToggle } from '@/components/compose/WritingCheckToggle'
import { Button } from '@/components/ui/button'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { MIN_WORDS } from '@/lib/aiScore/aiScore'

/** The checks that run as you write. They are set once and kept, so they wait behind one button. */
export function WritingChecks() {
  return (
    <Popover>
      <PopoverTrigger asChild>
        <Button type="button" variant="ghost" size="sm">
          <SpellCheck className="h-4 w-4" aria-hidden /> Writing checks
          <ChevronDown className="h-3.5 w-3.5 text-text-secondary" aria-hidden />
        </Button>
      </PopoverTrigger>
      <PopoverContent align="start" className="w-80 max-w-[calc(100vw-2rem)] space-y-4 p-4" aria-label="Writing checks">
        <div className="space-y-1">
          <WritingCheckToggle />
          <p className="pl-11 text-xs text-text-secondary">English only. It runs in your browser, so your text stays there.</p>
        </div>
        <div className="space-y-1">
          <ClicheToggle />
          <p className="pl-11 text-xs text-text-secondary">Marks stock phrases. The underlines are never posted.</p>
        </div>
        <p className="border-t border-border-subtle pt-3 text-xs text-text-secondary">
          An AI score appears under your text once it has {MIN_WORDS} words.
        </p>
      </PopoverContent>
    </Popover>
  )
}
