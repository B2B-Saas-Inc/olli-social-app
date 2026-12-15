import { CalendarDays } from 'lucide-react'
import type { CalendarWeekPreferences } from '@/api/preferences'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Switch } from '@/components/ui/switch'
import { clock } from '@/utils/postingWindows'

const hourLabel = (hour: number) => (hour === 24 ? 'Midnight' : hour === 0 ? 'Midnight' : clock(hour * 60))

/**
 * The week view's own display choices, kept per person: weekdays only, and the hours shown.
 * "Fit to posts" lets the grid size itself to the windows and this week's posts.
 */
export function WeekViewOptions({
  value,
  onChange,
}: {
  value: CalendarWeekPreferences
  onChange: (change: Partial<CalendarWeekPreferences>) => void
}) {
  const custom = value.start_hour != null && value.end_hour != null
  const start = value.start_hour ?? 9
  const end = value.end_hour ?? 17
  const summary = [value.weekdays_only ? 'Mon–Fri' : null, custom ? `${hourLabel(start)}–${hourLabel(end)}` : null].filter(Boolean).join(', ')

  return (
    <Popover>
      <PopoverTrigger asChild>
        <Button variant="outline" size="sm">
          <CalendarDays className="mr-2 h-4 w-4" aria-hidden />
          {summary ? `Showing ${summary}` : 'Days and hours'}
        </Button>
      </PopoverTrigger>
      <PopoverContent align="end" className="w-72 space-y-4 p-4">
        <div className="flex items-center justify-between gap-3">
          <Label htmlFor="week-weekdays-only" className="text-sm font-medium">Monday to Friday only</Label>
          <Switch
            id="week-weekdays-only"
            checked={value.weekdays_only}
            onCheckedChange={(checked) => onChange({ weekdays_only: checked })}
          />
        </div>
        <div className="space-y-2">
          <div className="flex items-center justify-between gap-3">
            <Label htmlFor="week-hours-custom" className="text-sm font-medium">Only show set hours</Label>
            <Switch
              id="week-hours-custom"
              checked={custom}
              onCheckedChange={(checked) => onChange(checked ? { start_hour: start, end_hour: end } : { start_hour: null, end_hour: null })}
            />
          </div>
          {custom ? (
            <div className="flex items-center gap-2">
              <Select value={String(start)} onValueChange={(v) => onChange({ start_hour: Number(v) })}>
                <SelectTrigger className="h-8" aria-label="From"><SelectValue /></SelectTrigger>
                <SelectContent>
                  {Array.from({ length: 24 }, (_, h) => h).filter((h) => h < end).map((h) => (
                    <SelectItem key={h} value={String(h)}>{hourLabel(h)}</SelectItem>
                  ))}
                </SelectContent>
              </Select>
              <span className="text-sm text-text-secondary">to</span>
              <Select value={String(end)} onValueChange={(v) => onChange({ end_hour: Number(v) })}>
                <SelectTrigger className="h-8" aria-label="To"><SelectValue /></SelectTrigger>
                <SelectContent>
                  {Array.from({ length: 24 }, (_, i) => i + 1).filter((h) => h > start).map((h) => (
                    <SelectItem key={h} value={String(h)}>{hourLabel(h)}</SelectItem>
                  ))}
                </SelectContent>
              </Select>
            </div>
          ) : (
            <p className="text-xs text-text-secondary">The week fits itself to your posting windows and this week's posts.</p>
          )}
        </div>
        <p className="text-xs text-text-tertiary">Only changes what you see. Posts outside these days and hours still publish.</p>
      </PopoverContent>
    </Popover>
  )
}
