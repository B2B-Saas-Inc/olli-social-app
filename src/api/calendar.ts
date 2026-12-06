import { apiClient, unwrapResource, unwrapResources } from './client'
import type { CalendarEvent, CreateCalendarEventInput, UpdateCalendarEventInput, CalendarEventFilters, PaginationMeta } from '@/types'

export const calendarApi = {
async list(workspaceId: string, filters?: CalendarEventFilters): Promise<{ events: CalendarEvent[]; meta?: PaginationMeta }> {
const response = await apiClient.get(`/workspaces/${workspaceId}/calendar_events`, { params: filters })
return {
events: unwrapResources(response.data.data),
meta: response.data.meta,
}
},

async get(workspaceId: string, eventId: string): Promise<CalendarEvent> {
const response = await apiClient.get(`/workspaces/${workspaceId}/calendar_events/${eventId}`)
return unwrapResource(response.data.data)
},

async create(workspaceId: string, data: CreateCalendarEventInput): Promise<CalendarEvent> {
const response = await apiClient.post(`/workspaces/${workspaceId}/calendar_events`, { calendar_event: data })
return unwrapResource(response.data.data)
},

async update(
  workspaceId: string,
  eventId: string,
  data: UpdateCalendarEventInput,
  recurrenceScope?: 'this' | 'this_and_future' | 'all'
): Promise<CalendarEvent> {
  const body: Record<string, unknown> = { calendar_event: data }
  if (recurrenceScope) body.recurrence_scope = recurrenceScope
  const response = await apiClient.put(
    `/workspaces/${workspaceId}/calendar_events/${eventId}`,
    body
  )
  return unwrapResource(response.data.data)
},

async retryThumbnail(workspaceId: string, eventId: string): Promise<CalendarEvent> {
  const response = await apiClient.post(`/workspaces/${workspaceId}/calendar_events/${eventId}/retry_thumbnail`)
  return unwrapResource(response.data.data)
},

async retry(workspaceId: string, eventId: string): Promise<CalendarEvent> {
  const response = await apiClient.post(`/workspaces/${workspaceId}/calendar_events/${eventId}/retry`)
  return unwrapResource(response.data.data)
},

async destroy(
  workspaceId: string,
  eventId: string,
  recurrenceScope?: 'this' | 'this_and_future' | 'all'
): Promise<void> {
  const data = recurrenceScope ? { recurrence_scope: recurrenceScope } : undefined
  await apiClient.delete(`/workspaces/${workspaceId}/calendar_events/${eventId}`, { data })
},
}

