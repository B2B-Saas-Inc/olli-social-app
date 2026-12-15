import { useMutation } from '@tanstack/react-query'
import { CalendarClock } from 'lucide-react'
import { postingWindowsApi, type PostingSlot } from '@/api/postingWindows'
import { Button } from '@/components/ui/button'
import { usePostingWindows } from '@/hooks/usePostingWindows'
import { apiErrorMessage } from '@/utils/apiError'
import { trackEvent } from '@/lib/posthog'

interface Props {
  workspaceId: string
  accountIds: string[]
  /** Called with the slot's time, for the time picker. */
  onPick: (at: Date) => void
  /** Where it is used, for the next_open_slot_used event (spec 17). */
  surface?: 'compose' | 'drafts'
}

function describe(slot: PostingSlot, timeZone: string): string {
  const when = new Intl.DateTimeFormat('en-US', {
    timeZone, weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit',
  }).format(new Date(slot.at))
  return `${when}, in ${slot.window_name}`
}

/**
 * Next open slot (spec 5.3, 8.6), offered before the time picker. Shows nothing
 * while the posting_windows module is off or no windows are set.
 */
export function NextSlotField({ workspaceId, accountIds, onPick, surface = 'compose' }: Props) {
  const { enabled, data } = usePostingWindows(workspaceId)
  const next = useMutation({
    mutationFn: () => postingWindowsApi.next(workspaceId, accountIds),
    onSuccess: (slot) => {
      if (!slot) return
      onPick(new Date(slot.at))
      trackEvent('next_open_slot_used', { surface })
    },
  })
  if (!enabled || !data || data.windows.length === 0) return null

  const slot = next.data
  return (
    <div className="space-y-1.5">
      <Button type="button" variant="outline" size="sm" onClick={() => next.mutate()} disabled={next.isPending || accountIds.length === 0}>
        <CalendarClock className="mr-2 h-4 w-4" aria-hidden />
        {next.isPending ? 'Finding a slot…' : 'Next open slot'}
      </Button>
      <p className="text-xs text-muted-foreground" role="status" aria-live="polite">
        {next.isError && apiErrorMessage(next.error, 'The next open slot could not be found.')}
        {next.isSuccess && (slot ? `${describe(slot, data.timeZone)} (${data.timeZone}).` : 'There is no open slot in the next four weeks.')}
      </p>
    </div>
  )
}

/** Spec 8.5's notice for the time in the picker: a warning, or why it will be refused. */
export function WindowNotice({ notice }: { notice: { text: string; refused: boolean } | null }) {
  if (!notice) return null
  return (
    <p className={notice.refused ? 'text-sm text-destructive' : 'text-sm text-status-warning-text'} role="alert">
      {notice.text}
    </p>
  )
}
