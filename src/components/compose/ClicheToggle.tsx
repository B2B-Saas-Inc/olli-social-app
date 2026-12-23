import { useId } from 'react'
import { Switch } from '@/components/ui/switch'
import { useUiPreferences } from '@/hooks/useUiPreferences'

/** Turns the cliché underlines in every post editor on or off for this person. */
export function ClicheToggle() {
  const { underlineCliches, setUnderlineCliches } = useUiPreferences()
  const id = useId()
  return (
    <div className="flex items-center gap-2" title="Marks stock phrases as you type. Only you see the underlines; they are never posted.">
      <Switch id={id} checked={underlineCliches} onCheckedChange={setUnderlineCliches} aria-describedby={`${id}-help`} />
      <label htmlFor={id} className="cursor-pointer text-xs text-text-secondary">Underline clichés</label>
      <span id={`${id}-help`} className="sr-only">Marks stock phrases as you type. Only you see the underlines; they are never posted.</span>
    </div>
  )
}
