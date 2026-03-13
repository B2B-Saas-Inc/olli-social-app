import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogFooter,
} from '@/components/ui/dialog'
import { Button } from '@/components/ui/button'

type Scope = 'this' | 'this_and_future' | 'all'

interface RecurrenceScopeDialogProps {
  open: boolean
  onClose: () => void
  onSelect: (scope: Scope) => void
  mode: 'edit' | 'delete'
}

const VERB: Record<'edit' | 'delete', { action: string }> = {
  edit: { action: 'Edit' },
  delete: { action: 'Delete' },
}

export function RecurrenceScopeDialog({
  open,
  onClose,
  onSelect,
  mode,
}: RecurrenceScopeDialogProps) {
  const { action } = VERB[mode]

  return (
    <Dialog open={open} onOpenChange={onClose}>
      <DialogContent className="max-w-sm">
        <DialogHeader>
          <DialogTitle>{action} recurring event</DialogTitle>
        </DialogHeader>
        <p className="text-sm text-muted-foreground">
          This event is part of a series. Which events would you like to {action.toLowerCase()}?
        </p>
        <div className="flex flex-col gap-2 py-2">
          <Button variant="outline" className="justify-start" onClick={() => onSelect('this')}>
            Just this event
          </Button>
          <Button
            variant="outline"
            className="justify-start"
            onClick={() => onSelect('this_and_future')}
          >
            This and all future events
          </Button>
          <Button variant="outline" className="justify-start" onClick={() => onSelect('all')}>
            All events in the series
          </Button>
        </div>
        <DialogFooter>
          <Button variant="ghost" onClick={onClose}>
            Cancel
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}
