import { apiClient, unwrapResource, unwrapResources } from './client'
import type { SupportTicket, SupportTicketMessage, CreateSupportTicketInput, CreateTicketMessageInput, PaginationMeta } from '@/types'

export const supportApi = {
async list(workspaceId: string, params?: { page?: number; per_page?: number }): Promise<{ tickets: SupportTicket[]; meta?: PaginationMeta }> {
const response = await apiClient.get(`/workspaces/${workspaceId}/support_tickets`, { params })
return {
tickets: unwrapResources(response.data.data),
meta: response.data.meta,
}
},

async get(workspaceId: string, ticketId: string): Promise<SupportTicket> {
const response = await apiClient.get(`/workspaces/${workspaceId}/support_tickets/${ticketId}`)
return unwrapResource(response.data.data)
},

async create(workspaceId: string, data: CreateSupportTicketInput): Promise<SupportTicket> {
const response = await apiClient.post(`/workspaces/${workspaceId}/support_tickets`, { support_ticket: data })
return unwrapResource(response.data.data)
},

async update(workspaceId: string, ticketId: string, data: { status: string }): Promise<SupportTicket> {
const response = await apiClient.put(`/workspaces/${workspaceId}/support_tickets/${ticketId}`, { support_ticket: data })
return unwrapResource(response.data.data)
},

async listMessages(workspaceId: string, ticketId: string): Promise<SupportTicketMessage[]> {
const response = await apiClient.get(`/workspaces/${workspaceId}/support_tickets/${ticketId}/messages`)
return unwrapResources(response.data.data)
},

async createMessage(workspaceId: string, ticketId: string, data: CreateTicketMessageInput): Promise<SupportTicketMessage> {
const response = await apiClient.post(`/workspaces/${workspaceId}/support_tickets/${ticketId}/messages`, {
message: data,
})
return unwrapResource(response.data.data)
},
}

