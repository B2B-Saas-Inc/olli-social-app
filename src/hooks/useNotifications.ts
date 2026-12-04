import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { notificationsApi } from '@/api/notifications'
import { useWorkspace } from './useWorkspace'
import { useIsSubscriptionBlocked } from './useSubscriptionBlock'

export function useNotifications() {
const { workspaceId } = useWorkspace()
const queryClient = useQueryClient()
const isBlocked = useIsSubscriptionBlocked()

const query = useQuery({
queryKey: ['notifications', workspaceId],
queryFn: () => notificationsApi.list(workspaceId, { per_page: 20 }),
enabled: !!workspaceId,
refetchInterval: isBlocked ? false : 30000, // Poll every 30 seconds
})

const markAsReadMutation = useMutation({
mutationFn: (notificationId: string) =>
notificationsApi.markAsRead(workspaceId, notificationId),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['notifications', workspaceId] })
},
})

const markAllReadMutation = useMutation({
mutationFn: () => notificationsApi.markAllRead(workspaceId),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['notifications', workspaceId] })
},
})

const notifications = query.data?.notifications || []
const unreadCount = notifications.filter((n) => !n.read).length

return {
notifications,
unreadCount,
isLoading: query.isLoading,
markAsRead: markAsReadMutation.mutate,
markAllRead: markAllReadMutation.mutate,
}
}

