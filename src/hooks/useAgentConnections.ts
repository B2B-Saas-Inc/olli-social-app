import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { agentConnectionsApi } from '@/api/agentConnections'

const KEY = ['agent-connections']

export function useAgentConnections(enabled = true) {
  return useQuery({ queryKey: KEY, queryFn: agentConnectionsApi.list, enabled })
}

export function useDisconnectAgent() {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: agentConnectionsApi.disconnect,
    onSuccess: () => queryClient.invalidateQueries({ queryKey: KEY }),
  })
}
