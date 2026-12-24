import { useState, useMemo, useEffect, useRef } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import {
  format, startOfMonth, endOfMonth, eachDayOfInterval, isSameMonth,
  isSameDay, addMonths, subMonths, isToday, parseISO,
} from 'date-fns'
import { ChevronLeft, ChevronRight, Plus, Pencil, Trash2, RefreshCw, ExternalLink, Images } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { calendarApi } from '@/api/calendar'
import { workspacesApi } from '@/api/workspaces'
import { socialAccountsApi } from '@/api/socialAccounts'
import { MediaField } from '@/components/compose/MediaList'
import { assetsApi } from '@/api/assets'
import { assetMedia } from '@/lib/mediaInfo'
import { ThreadEditor } from '@/components/compose/ThreadEditor'
import { AiScore } from '@/components/compose/AiScore'
import { ClicheToggle } from '@/components/compose/ClicheToggle'
import { WritingCheckToggle } from '@/components/compose/WritingCheckToggle'
import { MentionTextarea } from '@/components/compose/MentionTextarea'
import { displayText } from '@/lib/mentions'
import { useMentionDirectory } from '@/hooks/useMentionDirectory'
import { toMediaItems, type ComposerMedia } from '@/lib/composer'
import { accountLabel, fromLocalInput, networkName, toLocalInput } from '@/lib/social'
import { AccountBadge, NetworkLogo } from '@/components/social/NetworkLogo'
import { EventPreviewPane, ShareLinkControl } from './EventPreview'
import { apiErrorMessage } from '@/utils/apiError'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { YoutubeOptions } from '@/components/compose/YoutubeOptions'
import type { Version } from '@/lib/composer'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Switch } from '@/components/ui/switch'
import { RadioGroup, RadioGroupItem } from '@/components/ui/radio-group'
import { RecurrenceScopeDialog } from '@/components/shared/RecurrenceScopeDialog'
import { cn, platformColor, formatDate, getInitials } from '@/lib/utils'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import type { CalendarEvent, UpdateCalendarEventInput } from '@/types'
import type { RecurrenceRule, SocialPlatform } from '@/types'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { CalendarWeek } from './CalendarWeek'

const eventSchema = z.object({
  title: z.string().min(1, 'Title is required'),
  content: z.string().optional(),
  platform: z.string().optional(),
  scheduled_for: z.string().min(1, 'Date is required'),
  status: z.string().default('scheduled'),
  assigned_to_id: z.string().optional(),
  social_account_id: z.string().optional(),
})

type EventForm = z.infer<typeof eventSchema>

/** A post's files, in order; an older post names one. */
function eventItems(event: CalendarEvent): { asset_id: string; alt_text?: string }[] {
  if (event.media_items?.length) return event.media_items
  return event.media_asset_id ? [{ asset_id: event.media_asset_id }] : []
}

function estimateOccurrences(
  endType: 'after_occurrences' | 'by_date' | 'never',
  occurrences: number,
  scheduledFor: string,
  endsOn: string,
  frequency: 'daily' | 'weekly' | 'monthly',
  interval: number
): number {
  if (endType === 'never') return 365
  if (endType === 'after_occurrences') return occurrences
  if (!scheduledFor || !endsOn) return 0
  const daysPer = { daily: 1, weekly: 7, monthly: 30 }[frequency]
  const start = new Date(scheduledFor).getTime()
  const end = new Date(endsOn).getTime()
  const daysBetween = (end - start) / (1000 * 60 * 60 * 24)
  return Math.ceil(daysBetween / (interval * daysPer))
}

export default function CalendarPage() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [currentMonth, setCurrentMonth] = useState(new Date())
  // Spec 8.2: Week is the default while posting windows are on; Month keeps today's layout.
  const windowsOn = useModuleFlag('posting_windows')
  const [view, setView] = useState<'day' | 'week' | 'month'>('week')
  const showWeek = windowsOn && view !== 'month'
  const [createOpen, setCreateOpen] = useState(false)
  const [selectedEvent, setSelectedEvent] = useState<CalendarEvent | null>(null)
  // Which post is open, for answers that arrive after another was opened.
  const selectedRef = useRef<string | null>(null)
  useEffect(() => { selectedRef.current = selectedEvent?.id ?? null }, [selectedEvent])
  const [editMode, setEditMode] = useState(false)
  const [createFiles, setCreateFiles] = useState<ComposerMedia[]>([])
  const [editFiles, setEditFiles] = useState<ComposerMedia[]>([])
  const [youtube, setYoutube] = useState<Version>({})
  const [editReplies, setEditReplies] = useState<string[]>([])
  const [deleteId, setDeleteId] = useState<string | null>(null)

  // Recurrence state (create form)
  const [repeatEnabled, setRepeatEnabled] = useState(false)
  const [recurrenceFrequency, setRecurrenceFrequency] = useState<'daily' | 'weekly' | 'monthly'>('weekly')
  const [recurrenceInterval, setRecurrenceInterval] = useState(1)
  const [recurrenceEndType, setRecurrenceEndType] = useState<'after_occurrences' | 'by_date' | 'never'>('after_occurrences')
  const [recurrenceOccurrences, setRecurrenceOccurrences] = useState(4)
  const [recurrenceEndsOn, setRecurrenceEndsOn] = useState('')
  const [recurrenceDaysOfWeek, setRecurrenceDaysOfWeek] = useState<number[]>([])

  // Scope dialog state
  const [scopeDialogOpen, setScopeDialogOpen] = useState(false)
  const [scopeDialogMode, setScopeDialogMode] = useState<'edit' | 'delete'>('edit')
  const [pendingEditData, setPendingEditData] = useState<null | { id: string; data: Record<string, unknown> }>(null)
  const [pendingDeleteId, setPendingDeleteId] = useState<string | null>(null)

  // /calendar/:eventId (from a notification) opens that event in its own month
  const { eventId } = useParams()
  const navigate = useNavigate()
  const openedLink = useRef<string | null>(null)
  const linkedQuery = useQuery({
    queryKey: ['calendar_events', workspaceId, 'linked', eventId],
    queryFn: () => calendarApi.get(workspaceId, eventId!),
    enabled: !!workspaceId && !!eventId,
    retry: false,
    // Never open a remembered copy that may since have changed
    gcTime: 0,
  })

  useEffect(() => {
    const event = linkedQuery.data
    if (!event || openedLink.current === event.id) return
    openedLink.current = event.id
    setCurrentMonth(parseISO(event.scheduled_for))
    setSelectedEvent(event)
    setEditMode(false)
  }, [linkedQuery.data])

  useEffect(() => {
    if (!linkedQuery.isError) return
    toast.error("That calendar event couldn't be opened. It may have been deleted.")
    navigate('/calendar', { replace: true })
  }, [linkedQuery.isError, navigate])

  const monthStart = startOfMonth(currentMonth)
  const monthEnd = endOfMonth(currentMonth)

  const query = useQuery({
    queryKey: ['calendar_events', workspaceId, format(monthStart, 'yyyy-MM-dd'), format(monthEnd, 'yyyy-MM-dd')],
    // Every page: a busy month can hold more than one page of posts.
    queryFn: () => calendarApi.listAll(workspaceId, {
      start_date: monthStart.toISOString(),
      end_date: monthEnd.toISOString(),
    }),
    enabled: !!workspaceId,
    // Follow a post that is on its way out until it lands.
    refetchInterval: (q) => (q.state.data?.events.some((e) => e.status === 'publishing') ? 5000 : false),
  })

  const accountsQuery = useQuery({
    queryKey: ['social-accounts', workspaceId],
    queryFn: () => socialAccountsApi.list(workspaceId),
    enabled: !!workspaceId,
  })
  const accounts = accountsQuery.data?.accounts ?? []
  // The event being edited may keep an account that is no longer offered.
  const accountPlatform = (id: string | undefined) =>
    accounts.find((a) => a.id === id)?.platform ??
    (id && selectedEvent?.social_account?.id === id ? selectedEvent.social_account.platform : undefined)

  const membersQuery = useQuery({
    queryKey: ['memberships', workspaceId],
    queryFn: () => workspacesApi.listMemberships(workspaceId),
    enabled: !!workspaceId,
  })

  const createForm = useForm<EventForm>({ resolver: zodResolver(eventSchema), defaultValues: { status: 'scheduled' } })
  const editForm = useForm<EventForm>({ resolver: zodResolver(eventSchema) })
  useMentionDirectory(workspaceId, [selectedEvent?.content ?? '', ...(selectedEvent?.thread_replies ?? [])])

  const createMutation = useMutation({
    mutationFn: (data: EventForm) => {
      const recurrence: RecurrenceRule | undefined = repeatEnabled
        ? {
            frequency: recurrenceFrequency,
            interval: recurrenceInterval,
            end_type: recurrenceEndType,
            ...(recurrenceEndType === 'after_occurrences'
              ? { occurrences: recurrenceOccurrences }
              : recurrenceEndType === 'by_date'
              ? { ends_on: recurrenceEndsOn }
              : {}),
            ...(recurrenceFrequency === 'weekly' && recurrenceDaysOfWeek.length > 0
              ? { days_of_week: recurrenceDaysOfWeek }
              : {}),
          }
        : undefined

      return calendarApi.create(workspaceId, {
        ...data,
        platform: data.social_account_id ? undefined : data.platform,
        social_account_id: data.social_account_id || undefined,
        media_asset_id: createFiles[0]?.id,
        media_items: toMediaItems(createFiles),
        scheduled_for: fromLocalInput(data.scheduled_for),
        recurrence,
      })
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
      toast.success('Event created!')
      setCreateOpen(false)
      setCreateFiles([])
      createForm.reset()
      setRepeatEnabled(false)
      setRecurrenceInterval(1)
      setRecurrenceOccurrences(4)
      setRecurrenceEndsOn('')
      setRecurrenceDaysOfWeek([])
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'Failed to create event')),
  })

  const updateMutation = useMutation({
    mutationFn: ({ id, data, scope }: {
      id: string
      data: UpdateCalendarEventInput
      scope?: 'this' | 'this_and_future' | 'all'
    }) => calendarApi.update(workspaceId, id, data, scope),
    onSuccess: (updated) => {
      queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
      toast.success('Event updated!')
      setSelectedEvent(updated)
      setEditMode(false)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'Failed to update event')),
  })

  const thumbnailMutation = useMutation({
    mutationFn: (id: string) => calendarApi.retryThumbnail(workspaceId, id),
    onSuccess: event => { setSelectedEvent(event); queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] }) },
    onError: error => toast.error(apiErrorMessage(error, 'Thumbnail retry failed')),
  })

  const retryMutation = useMutation({
    mutationFn: (id: string) => calendarApi.retry(workspaceId, id),
    onSuccess: (updated) => {
      queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
      setSelectedEvent(updated)
      toast.success('Sending it again.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'Retry failed')),
  })

  const deleteMutation = useMutation({
    mutationFn: ({ id, scope }: { id: string; scope?: 'this' | 'this_and_future' | 'all' }) =>
      calendarApi.destroy(workspaceId, id, scope),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['calendar_events', workspaceId] })
      toast.success('Event deleted')
      setDeleteId(null)
      setPendingDeleteId(null)
      setSelectedEvent(null)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'Failed to delete event')),
  })

  const events = query.data?.events || []
  // Only an active member can be given an event. The current assignee stays listed.
  const members = (membersQuery.data || []).filter(
    (m) => m.status === 'active' || (m.user && m.user.id === selectedEvent?.assigned_to?.id)
  )

  // Keep an open event in step with the list, e.g. when publishing finishes.
  useEffect(() => {
    setSelectedEvent((current) => current && (query.data?.events.find((e) => e.id === current.id) ?? current))
  }, [query.data])

  const locked = !!selectedEvent?.auto_publish && ['publishing', 'processing', 'published'].includes(selectedEvent.status)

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

  const openDetail = (event: CalendarEvent) => {
    setSelectedEvent(event)
    setEditMode(false)
  }

  const openEdit = () => {
    if (!selectedEvent) return
    editForm.reset({
      title: selectedEvent.title,
      content: selectedEvent.content || '',
      platform: selectedEvent.platform || '',
      scheduled_for: toLocalInput(selectedEvent.scheduled_for),
      social_account_id: selectedEvent.social_account_id || '',
      status: selectedEvent.status,
      assigned_to_id: selectedEvent.assigned_to?.id || '',
    })
    const options = selectedEvent.youtube_options
    setYoutube({ visibility: (options?.visibility ?? 'private') as Version['visibility'], made_for_kids: options?.made_for_kids, thumbnail: options?.thumbnail_asset_id ? { id: options.thumbnail_asset_id, name: 'Attached thumbnail' } : null })
    setEditReplies(selectedEvent.thread_replies ?? [])
    const items = eventItems(selectedEvent)
    const attached = items.map((item, index): ComposerMedia => ({
      id: item.asset_id, name: items.length > 1 ? `Attached file ${index + 1}` : 'Attached file', ...(item.alt_text && { alt: item.alt_text }),
    }))
    setEditFiles(attached)
    // Names and pictures follow from the Library; a file it cannot read keeps its place.
    const eventId = selectedEvent.id
    Promise.all(attached.map((file) => assetsApi.get(workspaceId, file.id).then((asset) => ({ ...assetMedia(asset), ...(file.alt && { alt: file.alt }) }), () => file)))
      .then((files) => setEditFiles((current) => (selectedRef.current === eventId && current.every((file, at) => file.id === files[at]?.id) ? files : current)))
    setEditMode(true)
  }

  const closeDetail = () => {
    setSelectedEvent(null)
    setEditMode(false)
    if (eventId) {
      openedLink.current = null
      navigate('/calendar', { replace: true })
    }
  }

  const header = (description: string) => (
    <PageHeader
      title="Content Calendar"
      description={description}
      className="items-start [&_p]:max-w-2xl"
      action={
        <Button onClick={() => setCreateOpen(true)}>
          <Plus className="mr-2 h-4 w-4" /> New Event
        </Button>
      }
    />
  )

  const viewSwitch = (
    <div role="group" aria-label="Calendar view" className="inline-flex rounded-md border border-border-subtle bg-surface-muted p-0.5">
      {(['day', 'week', 'month'] as const).map((v) => (
        <button key={v} type="button" aria-pressed={view === v} onClick={() => setView(v)}
          className={cn('rounded px-3 py-1 text-sm capitalize', view === v ? 'bg-surface-raised font-semibold shadow-sm' : 'text-text-secondary')}>
          {v}
        </button>
      ))}
    </div>
  )

  return (
    <div>
      {!showWeek && header('Plan and schedule your content')}

      {showWeek ? (
        <CalendarWeek header={header} viewSwitch={viewSwitch} onOpenEvent={openDetail} mode={view === 'day' ? 'day' : 'week'} />
      ) : query.isLoading ? (
        <LoadingSpinner />
      ) : (
        <Card>
          <CardHeader className="flex flex-row items-center justify-between">
            <div className="flex items-center gap-4">
              {windowsOn && viewSwitch}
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
                          onClick={() => openDetail(event)}
                          aria-label={`${event.social_account ? `${event.social_account.name} on ${networkName(event.social_account.platform)}` : event.platform ? networkName(event.platform) : 'Planning entry'}: ${event.title}`}
                          className={cn(
                            'w-full text-left rounded px-1 py-0.5 text-[11px] truncate',
                            event.platform ? platformColor(event.platform) : 'bg-primary/10 text-primary'
                          )}
                        >
                          <span className="flex items-center gap-1 truncate">
                            <AccountBadge
                              platform={event.social_account?.platform ?? event.platform}
                              name={event.social_account?.name ?? event.creator?.display_name}
                              avatarUrl={event.social_account?.avatar_url ?? (event.social_account ? null : event.creator?.photo_url)}
                              size="xs"
                            />
                            {event.recurrence_series_id && (
                              <RefreshCw className="h-2.5 w-2.5 shrink-0 opacity-70" />
                            )}
                            <span className="truncate">{event.title}</span>
                            {eventItems(event).length > 1 && (
                              <span className="ml-auto flex shrink-0 items-center gap-0.5 opacity-70" aria-label={`${eventItems(event).length} images`}>
                                <Images className="h-2.5 w-2.5" aria-hidden="true" />{eventItems(event).length}
                              </span>
                            )}
                          </span>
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
        <DialogContent className="max-h-[90vh] overflow-y-auto">
          <DialogHeader>
            <DialogTitle>Create Calendar Event</DialogTitle>
          </DialogHeader>
          <form onSubmit={createForm.handleSubmit((d) => createMutation.mutate(d))} className="space-y-4">
            <div className="space-y-2">
              <Label>Title</Label>
              <Input placeholder="Event title" {...createForm.register('title')} />
              {createForm.formState.errors.title && <p className="text-sm text-destructive">{createForm.formState.errors.title.message}</p>}
            </div>
            <div className="space-y-2">
              <Label>Content</Label>
              <Textarea placeholder="Event content..." {...createForm.register('content')} />
            </div>
            <div className="space-y-2">
              <Label>Publish to</Label>
              <Select
                value={createForm.watch('social_account_id') || 'none'}
                onValueChange={(v) => createForm.setValue('social_account_id', v === 'none' ? '' : v)}
              >
                <SelectTrigger><SelectValue /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="none">Nowhere (planning entry only)</SelectItem>
                  {accounts.map((a) => <SelectItem key={a.id} value={a.id}>{accountLabel(a)}</SelectItem>)}
                </SelectContent>
              </Select>
              {createForm.watch('social_account_id') && (
                <>
                  <p className="text-xs text-muted-foreground">The content below is posted at the time you choose.</p>
                  <MediaField workspaceId={workspaceId} files={createFiles} onChange={setCreateFiles}
                    platforms={[accountPlatform(createForm.watch('social_account_id'))].filter((p): p is SocialPlatform => !!p)} />
                </>
              )}
            </div>
            <div className="grid grid-cols-2 gap-4">
              {!createForm.watch('social_account_id') && (
              <div className="space-y-2">
                <Label>Platform</Label>
                <Select onValueChange={(v) => createForm.setValue('platform', v)}>
                  <SelectTrigger><SelectValue placeholder="Select platform" /></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="linkedin">LinkedIn</SelectItem>
                    <SelectItem value="twitter">X</SelectItem>
                    <SelectItem value="facebook">Facebook</SelectItem>
                    <SelectItem value="instagram">Instagram</SelectItem>
                    <SelectItem value="slack">Slack</SelectItem>
                  </SelectContent>
                </Select>
              </div>
              )}
              <div className="space-y-2">
                <Label>Date & Time</Label>
                <Input type="datetime-local" {...createForm.register('scheduled_for')} />
                {createForm.formState.errors.scheduled_for && <p className="text-sm text-destructive">{createForm.formState.errors.scheduled_for.message}</p>}
              </div>
            </div>

            {/* Repeat toggle */}
            <div className="flex items-center justify-between">
              <Label>Repeat</Label>
              <Switch checked={repeatEnabled} onCheckedChange={setRepeatEnabled} />
            </div>

            {repeatEnabled && (
              <div className="space-y-3 border rounded-md p-3">
                <div className="grid grid-cols-2 gap-3">
                  <div className="space-y-1">
                    <Label className="text-xs">Frequency</Label>
                    <Select
                      value={recurrenceFrequency}
                      onValueChange={(v) => {
                        setRecurrenceFrequency(v as typeof recurrenceFrequency)
                        if (v !== 'weekly') setRecurrenceDaysOfWeek([])
                      }}
                    >
                      <SelectTrigger><SelectValue /></SelectTrigger>
                      <SelectContent>
                        <SelectItem value="daily">Daily</SelectItem>
                        <SelectItem value="weekly">Weekly</SelectItem>
                        <SelectItem value="monthly">Monthly</SelectItem>
                      </SelectContent>
                    </Select>
                  </div>
                  <div className="space-y-1">
                    <Label className="text-xs">Every</Label>
                    <Input
                      type="number"
                      min={1}
                      value={recurrenceInterval}
                      onChange={(e) => setRecurrenceInterval(Math.max(1, parseInt(e.target.value) || 1))}
                    />
                  </div>
                </div>

                {recurrenceFrequency === 'weekly' && (
                  <div className="space-y-1">
                    <Label className="text-xs">Repeat on</Label>
                    <div className="flex gap-1">
                      {(['S', 'M', 'T', 'W', 'T', 'F', 'S'] as const).map((label, idx) => (
                        <button
                          key={idx}
                          type="button"
                          onClick={() =>
                            setRecurrenceDaysOfWeek((prev) =>
                              prev.includes(idx) ? prev.filter((d) => d !== idx) : [...prev, idx]
                            )
                          }
                          className={cn(
                            'h-8 w-8 rounded-full text-xs font-medium border transition-colors',
                            recurrenceDaysOfWeek.includes(idx)
                              ? 'bg-primary text-primary-foreground border-primary'
                              : 'bg-background text-muted-foreground border-input hover:bg-accent'
                          )}
                        >
                          {label}
                        </button>
                      ))}
                    </div>
                  </div>
                )}

                <div className="space-y-2">
                  <Label className="text-xs">Ends</Label>
                  <RadioGroup
                    value={recurrenceEndType}
                    onValueChange={(v) => setRecurrenceEndType(v as 'after_occurrences' | 'by_date' | 'never')}
                    className="space-y-1"
                  >
                    <div className="flex items-center gap-2">
                      <RadioGroupItem value="after_occurrences" id="after" />
                      <label htmlFor="after" className="text-sm">After</label>
                      <Input
                        type="number"
                        min={1}
                        max={365}
                        className="w-20 h-7"
                        value={recurrenceOccurrences}
                        onChange={(e) => setRecurrenceOccurrences(Math.min(365, Math.max(1, parseInt(e.target.value) || 1)))}
                        disabled={recurrenceEndType !== 'after_occurrences'}
                      />
                      <span className="text-sm text-muted-foreground">occurrences</span>
                    </div>
                    <div className="flex items-center gap-2">
                      <RadioGroupItem value="by_date" id="by_date" />
                      <label htmlFor="by_date" className="text-sm">By date</label>
                      <Input
                        type="date"
                        className="h-7"
                        value={recurrenceEndsOn}
                        onChange={(e) => setRecurrenceEndsOn(e.target.value)}
                        disabled={recurrenceEndType !== 'by_date'}
                      />
                    </div>
                    <div className="flex items-center gap-2">
                      <RadioGroupItem value="never" id="never" />
                      <label htmlFor="never" className="text-sm">Never</label>
                    </div>
                  </RadioGroup>
                </div>

                {(() => {
                  const scheduled = createForm.watch('scheduled_for')
                  const est = estimateOccurrences(
                    recurrenceEndType, recurrenceOccurrences, scheduled,
                    recurrenceEndsOn, recurrenceFrequency, recurrenceInterval
                  )
                  return est > 365 ? (
                    <p className="text-xs text-status-warning-text">
                      This series will be capped at 365 occurrences.
                    </p>
                  ) : null
                })()}
              </div>
            )}

            <div className="space-y-2">
              <Label>Assign to</Label>
              <Select onValueChange={(v) => createForm.setValue('assigned_to_id', v === 'none' ? '' : v)}>
                <SelectTrigger><SelectValue placeholder="Select member (optional)" /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="none">Unassigned</SelectItem>
                  {members.map((m) => (
                    <SelectItem key={m.id} value={m.user?.id || m.id}>
                      {m.user?.display_name || m.user?.email || 'Unknown'}
                    </SelectItem>
                  ))}
                </SelectContent>
              </Select>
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

      {/* Event Detail / Edit Dialog */}
      <Dialog open={!!selectedEvent} onOpenChange={closeDetail}>
        <DialogContent className={cn('max-h-[90vh] overflow-y-auto', !editMode && 'sm:max-w-5xl')}>
          {selectedEvent && !editMode && (
            <>
              <DialogHeader>
                <div className="flex items-start justify-between gap-2">
                  <DialogTitle>{selectedEvent.title}</DialogTitle>
                  <div className="flex gap-1 shrink-0">
                    <Button variant="ghost" size="icon" className="h-7 w-7" onClick={openEdit}>
                      <Pencil className="h-3.5 w-3.5" />
                    </Button>
                    <Button
                      variant="ghost"
                      size="icon"
                      className="h-7 w-7 hover:text-destructive"
                      onClick={() => {
                        if (selectedEvent?.recurrence_series_id) {
                          setPendingDeleteId(selectedEvent.id)
                          setScopeDialogMode('delete')
                          setScopeDialogOpen(true)
                        } else {
                          setDeleteId(selectedEvent!.id)
                        }
                      }}
                    >
                      <Trash2 className="h-3.5 w-3.5" />
                    </Button>
                  </div>
                </div>
              </DialogHeader>
              <div className="grid gap-6 md:grid-cols-[minmax(0,1fr)_18rem]">
              <EventPreviewPane workspaceId={workspaceId} event={selectedEvent} />
              <div className="space-y-4 md:border-l md:border-border-subtle md:pl-6">
                <div className="flex items-center gap-2">
                  {(selectedEvent.auto_publish || selectedEvent.status !== 'scheduled') && (
                    <StatusBadge status={selectedEvent.status} />
                  )}
                  {selectedEvent.platform && (
                    <Badge variant="secondary" className="gap-1">
                      <NetworkLogo platform={selectedEvent.platform} className="h-3 w-3" />
                      {networkName(selectedEvent.platform)}
                    </Badge>
                  )}
                </div>
                {selectedEvent.external_post_url && (
                  <Button asChild size="sm" className="w-full">
                    <a href={selectedEvent.external_post_url} target="_blank" rel="noreferrer noopener">
                      View live post <ExternalLink className="ml-1.5 h-3.5 w-3.5" />
                    </a>
                  </Button>
                )}
                {selectedEvent.social_account ? (
                  <div className="flex items-center gap-2 text-sm">
                    <AccountBadge platform={selectedEvent.social_account.platform} name={selectedEvent.social_account.name} avatarUrl={selectedEvent.social_account.avatar_url} size="sm" />
                    <span>{selectedEvent.status === 'published' ? 'Posted to' : 'Publishes to'} <span className="font-medium">{selectedEvent.social_account.name}</span>{/[.!?]$/.test(selectedEvent.social_account.name) ? '' : '.'}</span>
                  </div>
                ) : (
                  <p className="text-sm">Planning entry. Nothing is posted automatically.</p>
                )}
                <p className="text-sm">
                  {eventItems(selectedEvent).length > 1 && ` ${eventItems(selectedEvent).length} images, posted in order.`}
                </p>
                {selectedEvent.platform === 'youtube' && <section aria-label="YouTube delivery" className="space-y-1 text-sm">
                  <p>{selectedEvent.youtube_delivery?.processing ?? 'Upload not confirmed'}</p>
                  <p>Requested visibility: {selectedEvent.youtube_options?.visibility ?? 'private'}. Confirmed visibility: {selectedEvent.youtube_delivery?.actual_visibility ?? 'not yet known'}.</p>
                  {selectedEvent.youtube_delivery?.thumbnail && <p>Thumbnail: {selectedEvent.youtube_delivery.thumbnail}</p>}
                  {selectedEvent.status === 'published' && selectedEvent.youtube_delivery?.thumbnail?.startsWith('Custom thumbnail not applied') &&
                    <Button size="sm" variant="outline" disabled={thumbnailMutation.isPending} onClick={() => thumbnailMutation.mutate(selectedEvent.id)}>Retry thumbnail only</Button>}
                </section>}
                {selectedEvent.status === 'failed' && selectedEvent.publish_error && (
                  <div role="alert" className="space-y-2 rounded-md border border-destructive/40 p-3">
                    <p className="text-sm text-destructive">{selectedEvent.publish_error}</p>
                    {selectedEvent.auto_publish && (
                      <Button size="sm" variant="outline" disabled={retryMutation.isPending} onClick={() => retryMutation.mutate(selectedEvent.id)}>
                        <RefreshCw className="mr-1 h-3 w-3" /> Retry now
                      </Button>
                    )}
                  </div>
                )}
                {!!selectedEvent.engagements?.length && (
                  <section>
                    <h4 className="text-sm font-medium">Scheduled engagements</h4>
                    <ul className="space-y-1 text-sm">
                      {selectedEvent.engagements.map(a => (
                        <li key={a.id}>{a.actor_name} · Auto-{a.kind} · {a.delay_minutes ? `+${a.delay_minutes} min` : 'At publication'} · {a.status}</li>
                      ))}
                    </ul>
                  </section>
                )}
                <div>
                  <p className="text-sm text-muted-foreground">Scheduled for</p>
                  <p className="text-sm font-medium">{formatDate(selectedEvent.scheduled_for, 'MMM d, yyyy h:mm a')}</p>
                </div>
                {selectedEvent.assigned_to && (
                  <div>
                    <p className="text-sm text-muted-foreground">Assigned to</p>
                    <div className="flex items-center gap-2 mt-1">
                      <Avatar className="h-6 w-6">
                        <AvatarImage src={selectedEvent.assigned_to.photo_url || undefined} />
                        <AvatarFallback className="text-xs">
                          {getInitials(selectedEvent.assigned_to.display_name || selectedEvent.assigned_to.email)}
                        </AvatarFallback>
                      </Avatar>
                      <p className="text-sm font-medium">
                        {selectedEvent.assigned_to.display_name || selectedEvent.assigned_to.email}
                      </p>
                    </div>
                  </div>
                )}
                <ShareLinkControl workspaceId={workspaceId} event={selectedEvent} />
              </div>
              </div>
            </>
          )}

          {selectedEvent && editMode && (
            <>
              <DialogHeader>
                <DialogTitle>Edit Event</DialogTitle>
              </DialogHeader>
              <form
                onSubmit={editForm.handleSubmit((d) => {
                  const publishes = !!d.social_account_id
                  // A sent post keeps its content; only its calendar details can change.
                  const payload: UpdateCalendarEventInput = locked
                    ? { title: d.title, assigned_to_id: d.assigned_to_id || undefined }
                    : {
                        title: d.title,
                        content: d.content,
                        ...(accountPlatform(d.social_account_id) === 'youtube' && { youtube_options: { visibility: youtube.visibility ?? 'private', made_for_kids: youtube.made_for_kids, thumbnail_asset_id: youtube.thumbnail?.id ?? null } }),
                        platform: publishes ? undefined : d.platform,
                        scheduled_for: fromLocalInput(d.scheduled_for),
                        status: publishes ? undefined : d.status,
                        social_account_id: d.social_account_id ?? '',
                        media_asset_id: editFiles[0]?.id ?? '',
                        media_items: toMediaItems(editFiles),
                        // Only a post going to X can carry a thread.
                        thread_replies: accountPlatform(d.social_account_id) === 'twitter' ? editReplies : [],
                        assigned_to_id: d.assigned_to_id || undefined,
                      }
                  if (selectedEvent?.recurrence_series_id) {
                    setPendingEditData({ id: selectedEvent.id, data: payload as Record<string, unknown> })
                    setScopeDialogMode('edit')
                    setScopeDialogOpen(true)
                  } else {
                    updateMutation.mutate({ id: selectedEvent!.id, data: payload })
                  }
                })}
                className="space-y-4"
              >
                <div className="space-y-2">
                  <Label>Title</Label>
                  <Input {...editForm.register('title')} />
                  {editForm.formState.errors.title && <p className="text-sm text-destructive">{editForm.formState.errors.title.message}</p>}
                </div>
                {locked ? (
                  <p className="text-sm text-muted-foreground">
                    This post has been sent, so its content, account and time cannot change.
                  </p>
                ) : (
                  <>
                    <div className="space-y-2">
                      <Label>Content</Label>
                      <MentionTextarea
                        aria-label="Content"
                        value={editForm.watch('content') ?? ''}
                        onChange={(content) => editForm.setValue('content', content, { shouldDirty: true })}
                        readOnly={(selectedEvent.thread_posted_count ?? 0) > 0}
                      />
                      <div className="flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
                        <p className="min-w-0 flex-1 basis-56 text-xs text-text-secondary"><AiScore text={displayText(editForm.watch('content') ?? '')} /></p>
                        <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
                          <WritingCheckToggle />
                          <ClicheToggle />
                        </div>
                      </div>
                    </div>
                    {accountPlatform(editForm.watch('social_account_id')) === 'youtube' && <YoutubeOptions workspaceId={workspaceId} value={youtube} change={patch => setYoutube(current => ({ ...current, ...patch }))}
                      visibilities={accounts.find(a => a.id === editForm.watch('social_account_id'))?.youtube_visibilities ?? ['private']} />}
                    {accountPlatform(editForm.watch('social_account_id')) === 'twitter' && (
                      <div className="space-y-2">
                        <Label>Thread replies</Label>
                        <ThreadEditor
                          posts={editReplies}
                          onChange={setEditReplies}
                          firstPosition={2}
                          locked={Math.max((selectedEvent.thread_posted_count ?? 0) - 1, 0)}
                        />
                      </div>
                    )}
                    <div className="space-y-2">
                      <Label>Publish to</Label>
                      <Select
                        value={editForm.watch('social_account_id') || 'none'}
                        onValueChange={(v) => editForm.setValue('social_account_id', v === 'none' ? '' : v)}
                      >
                        <SelectTrigger><SelectValue /></SelectTrigger>
                        <SelectContent>
                          <SelectItem value="none">Nowhere (planning entry only)</SelectItem>
                          {accounts.map((a) => <SelectItem key={a.id} value={a.id}>{accountLabel(a)}</SelectItem>)}
                          {selectedEvent.social_account && !accounts.some((a) => a.id === selectedEvent.social_account_id) && (
                            <SelectItem value={selectedEvent.social_account.id}>{selectedEvent.social_account.name}</SelectItem>
                          )}
                        </SelectContent>
                      </Select>
                      {editForm.watch('social_account_id') && (
                        <MediaField workspaceId={workspaceId} files={editFiles} onChange={setEditFiles}
                          platforms={[accountPlatform(editForm.watch('social_account_id'))].filter((p): p is SocialPlatform => !!p)} />
                      )}
                    </div>
                    {!editForm.watch('social_account_id') && (
                      <div className="grid grid-cols-2 gap-4">
                        <div className="space-y-2">
                          <Label>Platform</Label>
                          <Select
                            defaultValue={selectedEvent.platform || ''}
                            onValueChange={(v) => editForm.setValue('platform', v === 'none' ? '' : v)}
                          >
                            <SelectTrigger><SelectValue placeholder="Select platform" /></SelectTrigger>
                            <SelectContent>
                              <SelectItem value="none">None</SelectItem>
                              <SelectItem value="linkedin">LinkedIn</SelectItem>
                              <SelectItem value="twitter">X</SelectItem>
                              <SelectItem value="facebook">Facebook</SelectItem>
                              <SelectItem value="instagram">Instagram</SelectItem>
                              <SelectItem value="slack">Slack</SelectItem>
                            </SelectContent>
                          </Select>
                        </div>
                        <div className="space-y-2">
                          <Label>Status</Label>
                          <Select defaultValue={selectedEvent.status} onValueChange={(v) => editForm.setValue('status', v)}>
                            <SelectTrigger><SelectValue /></SelectTrigger>
                            <SelectContent>
                              <SelectItem value="scheduled">Scheduled</SelectItem>
                              <SelectItem value="published">Published</SelectItem>
                              <SelectItem value="failed">Failed</SelectItem>
                            </SelectContent>
                          </Select>
                        </div>
                      </div>
                    )}
                    <div className="space-y-2">
                      <Label>Date & Time</Label>
                      <Input type="datetime-local" {...editForm.register('scheduled_for')} />
                    </div>
                  </>
                )}
                <div className="space-y-2">
                  <Label>Assign to</Label>
                  <Select
                    defaultValue={selectedEvent.assigned_to?.id || 'none'}
                    onValueChange={(v) => editForm.setValue('assigned_to_id', v === 'none' ? '' : v)}
                  >
                    <SelectTrigger><SelectValue placeholder="Select member (optional)" /></SelectTrigger>
                    <SelectContent>
                      <SelectItem value="none">Unassigned</SelectItem>
                      {members.map((m) => (
                        <SelectItem key={m.id} value={m.user?.id || m.id}>
                          {m.user?.display_name || m.user?.email || 'Unknown'}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <DialogFooter>
                  <Button type="button" variant="outline" onClick={() => setEditMode(false)}>Cancel</Button>
                  <Button type="submit" disabled={updateMutation.isPending}>
                    {updateMutation.isPending ? 'Saving...' : 'Save Changes'}
                  </Button>
                </DialogFooter>
              </form>
            </>
          )}
        </DialogContent>
      </Dialog>

      {/* Delete Confirmation */}
      <ConfirmDialog
        open={!!deleteId}
        onOpenChange={() => setDeleteId(null)}
        title="Delete Event"
        description="Are you sure you want to delete this calendar event? This action cannot be undone."
        confirmLabel="Delete"
        onConfirm={() => deleteId && deleteMutation.mutate({ id: deleteId })}
        loading={deleteMutation.isPending}
      />

      {/* Recurrence scope dialog */}
      <RecurrenceScopeDialog
        open={scopeDialogOpen}
        onClose={() => {
          setScopeDialogOpen(false)
          setPendingEditData(null)
          setPendingDeleteId(null)
        }}
        mode={scopeDialogMode}
        onSelect={(scope) => {
          setScopeDialogOpen(false)
          if (scopeDialogMode === 'edit' && pendingEditData) {
            updateMutation.mutate({
              id: pendingEditData.id,
              data: pendingEditData.data as UpdateCalendarEventInput,
              scope,
            })
            setPendingEditData(null)
          } else if (scopeDialogMode === 'delete' && pendingDeleteId) {
            deleteMutation.mutate({ id: pendingDeleteId, scope })
            setPendingDeleteId(null)
          }
        }}
      />
    </div>
  )
}
