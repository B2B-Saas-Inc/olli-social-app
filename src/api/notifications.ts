import { apiClient, unwrapResources } from './client'
import type { Notification, PaginationMeta } from '@/types'

export const notificationsApi = {
async list(workspaceId: string, params?: { page?: number; per_page?: number }): Promise<{ notifications: Notification[]; meta?: PaginationMeta }> {
const response = await apiClient.get(`/workspaces/${workspaceId}/notifications`, { params })
return {
notifications: unwrapResources(response.data.data),
meta: response.data.meta,
}
},

async markAsRead(workspaceId: string, notificationId: string): Promise<void> {
await apiClient.put(`/workspaces/${workspaceId}/notifications/${notificationId}`, {
notification: { read: true },
})
},

async markAllRead(workspaceId: string): Promise<void> {
await apiClient.post(`/workspaces/${workspaceId}/notifications/mark_all_read`)
},

async destroy(workspaceId: string, notificationId: string): Promise<void> {
await apiClient.delete(`/workspaces/${workspaceId}/notifications/${notificationId}`)
},
}

