import { useId } from 'react'
import { Switch } from '@/components/ui/switch'
import { useTrack } from '@/hooks/useTrack'
import { useWritingCheckStore } from '@/stores/writingCheckStore'

const HELP = 'Checks English as you write. It runs in this browser, so your text is not sent anywhere. The first use downloads about 8 MB.'

/** Turns the spelling and grammar check on or off in this browser. */
export function WritingCheckToggle() {
  const { on, setOn } = useWritingCheckStore()
  const track = useTrack()
  const id = useId()
  return (
    <div className="flex items-center gap-2" title={HELP}>
      <Switch id={id} checked={on} aria-describedby={`${id}-help`}
        onCheckedChange={(next) => { track('writing_check_changed', { on: next }); setOn(next) }} />
      <label htmlFor={id} className="cursor-pointer text-xs text-text-secondary">Spelling and grammar</label>
      <span id={`${id}-help`} className="sr-only">{HELP}</span>
    </div>
  )
}
