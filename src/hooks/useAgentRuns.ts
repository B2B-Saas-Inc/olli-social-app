import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useWorkspace } from './useWorkspace'
import { agentRunsApi, isFinished, type AgentBrief } from '@/api/agentRuns'

const key = (workspaceId: string) => ['agent-runs', workspaceId]

/** One run, checked every few seconds until it finishes. */
export function useAgentRun(id: string | null) {
  const { workspaceId } = useWorkspace()
  const client = useQueryClient()
  return useQuery({
    queryKey: [...key(workspaceId), id],
    queryFn: async () => {
      const run = await agentRunsApi.get(workspaceId, id as string)
      if (isFinished(run)) client.invalidateQueries({ queryKey: ['drafts', workspaceId] })
      return run
    },
    enabled: !!workspaceId && !!id,
    refetchInterval: (query) => (isFinished(query.state.data) ? false : 3000),
  })
}

/** The runs this person started, newest first, checked while any is still writing. */
export function useAgentRunList() {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: [...key(workspaceId), 'list'],
    queryFn: () => agentRunsApi.list(workspaceId),
    enabled: !!workspaceId,
    refetchInterval: (query) => (query.state.data?.some((run) => !isFinished(run)) ? 5000 : false),
  })
}

export function useStartAgentRun() {
  const { workspaceId } = useWorkspace()
  const client = useQueryClient()
  return useMutation({
    mutationFn: (brief: AgentBrief) => agentRunsApi.create(workspaceId, brief),
    onSuccess: () => client.invalidateQueries({ queryKey: key(workspaceId) }),
  })
}
