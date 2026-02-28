import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import {
  notificationPreferencesApi,
  type NotificationPreferences,
} from '@/api/notificationPreferences'

export function useNotificationPreferences(workspaceId: string) {
  return useQuery({
    queryKey: ['notification_preferences', workspaceId],
    queryFn: () => notificationPreferencesApi.get(workspaceId),
    enabled: !!workspaceId,
  })
}

export function useUpdateNotificationPreferences(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (preferences: NotificationPreferences) =>
      notificationPreferencesApi.update(workspaceId, preferences),
    onMutate: async (newPreferences) => {
      await queryClient.cancelQueries({
        queryKey: ['notification_preferences', workspaceId],
      })
      const previous = queryClient.getQueryData<NotificationPreferences>([
        'notification_preferences',
        workspaceId,
      ])
      queryClient.setQueryData(
        ['notification_preferences', workspaceId],
        newPreferences
      )
      return { previous }
    },
    onError: (_err, _vars, context) => {
      if (context?.previous) {
        queryClient.setQueryData(
          ['notification_preferences', workspaceId],
          context.previous
        )
      }
      toast.error('Failed to update notification preferences')
    },
    onSuccess: () => {
      toast.success('Notification preferences saved')
    },
    onSettled: () => {
      queryClient.invalidateQueries({
        queryKey: ['notification_preferences', workspaceId],
      })
    },
  })
}
