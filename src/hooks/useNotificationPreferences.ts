import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import {
  notificationPreferencesApi,
  type NotificationPreferences,
  type NotificationPreferencesState,
} from '@/api/notificationPreferences'

const preferencesKey = (workspaceId: string) => ['notification_preferences', workspaceId]

export function useNotificationPreferences(workspaceId: string) {
  return useQuery({
    queryKey: preferencesKey(workspaceId),
    queryFn: () => notificationPreferencesApi.get(workspaceId),
    enabled: !!workspaceId,
  })
}

export function useUpdateNotificationPreferences(workspaceId: string) {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (preferences: NotificationPreferences) =>
      notificationPreferencesApi.update(workspaceId, preferences),
    onMutate: async (preferences) => {
      await queryClient.cancelQueries({ queryKey: preferencesKey(workspaceId) })
      const previous = queryClient.getQueryData<NotificationPreferencesState>(
        preferencesKey(workspaceId)
      )
      if (previous) {
        queryClient.setQueryData<NotificationPreferencesState>(preferencesKey(workspaceId), {
          ...previous,
          preferences,
        })
      }
      return { previous }
    },
    onError: (_err, _vars, context) => {
      if (context?.previous) {
        queryClient.setQueryData(preferencesKey(workspaceId), context.previous)
      }
      toast.error('Failed to update notification preferences')
    },
    onSuccess: (preferences) => {
      queryClient.setQueryData<NotificationPreferencesState>(
        preferencesKey(workspaceId),
        (current) => (current ? { ...current, preferences } : current)
      )
      toast.success('Notification preferences saved')
    },
    onSettled: () => {
      queryClient.invalidateQueries({ queryKey: preferencesKey(workspaceId) })
    },
  })
}
