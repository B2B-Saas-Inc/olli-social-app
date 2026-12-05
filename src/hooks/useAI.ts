import { useMutation, useQueryClient } from '@tanstack/react-query'
import { aiApi } from '@/api/ai'
import { useWorkspace } from './useWorkspace'

function useAIMutation<Input, Result>(action: (workspaceId: string, input: Input) => Promise<Result>) {
  const { workspaceId, workspaceSlug } = useWorkspace()
  const client = useQueryClient()
  return useMutation({
    mutationFn: (input: Input) => action(workspaceId, input),
    onSuccess: () => client.invalidateQueries({ queryKey: ['plan-features', workspaceSlug] }),
  })
}

export const useGeneratePost = () => useAIMutation(aiApi.generate)
export const useImprovePost = () => useAIMutation(aiApi.improve)
export const usePostVariations = () => useAIMutation(aiApi.variations)
export const useHashtagSuggestions = () => useAIMutation(aiApi.hashtags)
export const useAnalyzePost = () => useAIMutation(aiApi.analyze)
export const useGenerateCampaign = () => useAIMutation(aiApi.campaignGenerate)
