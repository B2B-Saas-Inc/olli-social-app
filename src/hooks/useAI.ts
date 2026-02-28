import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { aiApi } from '@/api/ai'
import type {
  GeneratePostInput,
  ImprovePostInput,
  VariationsInput,
  HashtagsInput,
  AnalyzeInput,
} from '@/api/ai'
import { useWorkspace } from './useWorkspace'

export function useGeneratePost() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: GeneratePostInput) => aiApi.generate(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['ai-usage', workspaceId] })
    },
  })
}

export function useImprovePost() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: ImprovePostInput) => aiApi.improve(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['ai-usage', workspaceId] })
    },
  })
}

export function usePostVariations() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: VariationsInput) => aiApi.variations(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['ai-usage', workspaceId] })
    },
  })
}

export function useHashtagSuggestions() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: HashtagsInput) => aiApi.hashtags(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['ai-usage', workspaceId] })
    },
  })
}

export function useAnalyzePost() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: AnalyzeInput) => aiApi.analyze(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['ai-usage', workspaceId] })
    },
  })
}

export function useAIUsage() {
  const { workspaceId } = useWorkspace()

  return useQuery({
    queryKey: ['ai-usage', workspaceId],
    queryFn: () => aiApi.getUsage(workspaceId),
    enabled: !!workspaceId,
    staleTime: 1000 * 60 * 2, // 2 minutes
  })
}
