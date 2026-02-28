import { useState, useMemo } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import {
format, startOfMonth, endOfMonth, eachDayOfInterval, isSameMonth,
isSameDay, addMonths, subMonths, isToday, parseISO,
} from 'date-fns'
import { Calendar as CalIcon, ChevronLeft, ChevronRight, Plus } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { calendarApi } from '@/api/calendar'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { cn, platformColor, formatDate } from '@/lib/utils'
import type { CalendarEvent } from '@/types'

const createSchema = z.object({
title: z.string().min(1, 'Title is required'),
content: z.string().optional(),
platform: z.string().optional(),
scheduled_for: z.string().min(1, 'Date is required'),
status: z.string().default('scheduled'),
})

type CreateForm = z.infer<typeof createSchema>

export default function CalendarPage() {
const { workspaceId } = useWorkspace()
const queryClient = useQueryClient()
const [currentMonth, setCurrentMonth] = useState(new Date())
const [createOpen, setCreateOpen] = useState(false)
const [selectedEvent, setSelectedEvent] = useState<CalendarEvent | null>(null)

const monthStart = startOfMonth(currentMonth)
const monthEnd = endOfMonth(currentMonth)

const query = useQuery({
queryKey: ['calendar_events', workspaceId, format(monthStart, 'yyyy-MM-dd'), format(monthEnd, 'yyyy-MM-dd')],
queryFn: () => calendarApi.list(workspaceId, {
start_date: format(monthStart, 'yyyy-MM-dd'),
end_date: format(monthEnd, 'yyyy-MM-dd'),
}),
enabled: !!workspaceId,
})

const form = useForm<CreateForm>({ resolver: zodResolver(createSchema), defaultValues: { status: 'scheduled' } })

const createMutation = useMutation({
mutationFn: (data: CreateForm) => calendarApi.create(workspaceId, data),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
toast.success('Event created!')
setCreateOpen(false)
form.reset()
},
onError: () => toast.error('Failed to create event'),
})

const events = query.data?.events || []

const days = useMemo(() => {
const start = startOfMonth(currentMonth)
const end = endOfMonth(currentMonth)
const allDays = eachDayOfInterval({ start, end })

// Pad the start to align with weekday  
const startDay = start.getDay()  
const padBefore = Array.from({ length: startDay }, (_, i) => {  
  const d = new Date(start)  
  d.setDate(d.getDate() - (startDay - i))  
  return d  
})

// Pad end to fill grid  
const endDay = end.getDay()  
const padAfter = Array.from({ length: 6 - endDay }, (_, i) => {  
  const d = new Date(end)  
  d.setDate(d.getDate() + i + 1)  
  return d  
})

return [...padBefore, ...allDays, ...padAfter]  
}, [currentMonth])

const getEventsForDay = (day: Date) =>
events.filter((e) => {
try {
return isSameDay(parseISO(e.scheduled_for), day)
} catch {
return false
}
})

return (
<div>
<PageHeader
title="Content Calendar"
description="Plan and schedule your content"
action={
<Button onClick={() => setCreateOpen(true)}>
<Plus className="mr-2 h-4 w-4" /> New Event
</Button>
}
/>

  {query.isLoading ? (  
    <LoadingSpinner />  
  ) : (  
    <Card>  
      <CardHeader className="flex flex-row items-center justify-between">  
        <div className="flex items-center gap-4">  
          <Button variant="outline" size="icon" onClick={() => setCurrentMonth(subMonths(currentMonth, 1))}>  
            <ChevronLeft className="h-4 w-4" />  
          </Button>  
          <CardTitle className="text-lg">{format(currentMonth, 'MMMM yyyy')}</CardTitle>  
          <Button variant="outline" size="icon" onClick={() => setCurrentMonth(addMonths(currentMonth, 1))}>  
            <ChevronRight className="h-4 w-4" />  
          </Button>  
        </div>  
        <Button variant="outline" size="sm" onClick={() => setCurrentMonth(new Date())}>Today</Button>  
      </CardHeader>  
      <CardContent>  
        {/* Weekday headers */}  
        <div className="grid grid-cols-7 mb-1">  
          {['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'].map((d) => (  
            <div key={d} className="p-2 text-center text-xs font-medium text-muted-foreground">{d}</div>  
          ))}  
        </div>

        {/* Calendar grid */}  
        <div className="grid grid-cols-7 border-t border-l">  
          {days.map((day, idx) => {  
            const dayEvents = getEventsForDay(day)  
            const inMonth = isSameMonth(day, currentMonth)

            return (  
              <div  
                key={idx}  
                className={cn(  
                  'min-h-[100px] border-b border-r p-1',  
                  !inMonth && 'bg-muted/30',  
                  isToday(day) && 'bg-primary/5'  
                )}  
              >  
                <div className={cn(  
                  'mb-1 text-sm',  
                  isToday(day) ? 'font-bold text-primary' : inMonth ? 'text-foreground' : 'text-muted-foreground'  
                )}>  
                  {format(day, 'd')}  
                </div>  
                <div className="space-y-0.5">  
                  {dayEvents.slice(0, 3).map((event) => (  
                    <button  
                      key={event.id}  
                      onClick={() => setSelectedEvent(event)}  
                      className={cn(  
                        'w-full text-left rounded px-1 py-0.5 text-[11px] truncate',  
                        event.platform ? platformColor(event.platform) : 'bg-primary/10 text-primary'  
                      )}  
                    >  
                      {event.title}  
                    </button>  
                  ))}  
                  {dayEvents.length > 3 && (  
                    <p className="text-[10px] text-muted-foreground pl-1">+{dayEvents.length - 3} more</p>  
                  )}  
                </div>  
              </div>  
            )  
          })}  
        </div>  
      </CardContent>  
    </Card>  
  )}

  {/* Create Dialog */}  
  <Dialog open={createOpen} onOpenChange={setCreateOpen}>  
    <DialogContent>  
      <DialogHeader>  
        <DialogTitle>Create Calendar Event</DialogTitle>  
      </DialogHeader>  
      <form onSubmit={form.handleSubmit((d) => createMutation.mutate(d))} className="space-y-4">  
        <div className="space-y-2">  
          <Label>Title</Label>  
          <Input placeholder="Event title" {...form.register('title')} />  
          {form.formState.errors.title && <p className="text-sm text-destructive">{form.formState.errors.title.message}</p>}  
        </div>  
        <div className="space-y-2">  
          <Label>Content</Label>  
          <Textarea placeholder="Event content..." {...form.register('content')} />  
        </div>  
        <div className="grid grid-cols-2 gap-4">  
          <div className="space-y-2">  
            <Label>Platform</Label>  
            <Select onValueChange={(v) => form.setValue('platform', v)}>  
              <SelectTrigger><SelectValue placeholder="Select platform" /></SelectTrigger>  
              <SelectContent>  
                <SelectItem value="linkedin">LinkedIn</SelectItem>  
                <SelectItem value="twitter">Twitter</SelectItem>  
                <SelectItem value="slack">Slack</SelectItem>  
              </SelectContent>  
            </Select>  
          </div>  
          <div className="space-y-2">  
            <Label>Date & Time</Label>  
            <Input type="datetime-local" {...form.register('scheduled_for')} />  
            {form.formState.errors.scheduled_for && <p className="text-sm text-destructive">{form.formState.errors.scheduled_for.message}</p>}  
          </div>  
        </div>  
        <DialogFooter>  
          <Button type="button" variant="outline" onClick={() => setCreateOpen(false)}>Cancel</Button>  
          <Button type="submit" disabled={createMutation.isPending}>  
            {createMutation.isPending ? 'Creating...' : 'Create Event'}  
          </Button>  
        </DialogFooter>  
      </form>  
    </DialogContent>  
  </Dialog>

  {/* Event Detail Dialog */}  
  <Dialog open={!!selectedEvent} onOpenChange={() => setSelectedEvent(null)}>  
    <DialogContent>  
      <DialogHeader>  
        <DialogTitle>{selectedEvent?.title}</DialogTitle>  
      </DialogHeader>  
      {selectedEvent && (  
        <div className="space-y-3">  
          <div className="flex items-center gap-2">  
            <StatusBadge status={selectedEvent.status} />  
            {selectedEvent.platform && (  
              <Badge variant="secondary" className={platformColor(selectedEvent.platform)}>  
                {selectedEvent.platform}  
              </Badge>  
            )}  
          </div>  
          <div>  
            <p className="text-sm text-muted-foreground">Scheduled for</p>  
            <p className="text-sm font-medium">{formatDate(selectedEvent.scheduled_for, 'MMM d, yyyy h:mm a')}</p>  
          </div>  
          {selectedEvent.content && (  
            <div>  
              <p className="text-sm text-muted-foreground">Content</p>  
              <p className="text-sm whitespace-pre-wrap">{selectedEvent.content}</p>  
            </div>  
          )}  
        </div>  
      )}  
    </DialogContent>  
  </Dialog>  
</div>  
)
}

