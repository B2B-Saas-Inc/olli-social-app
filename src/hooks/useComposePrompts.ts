import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useWorkspace } from './useWorkspace'
import {
  composePromptsApi,
  adminComposePromptsApi,
} from '@/api/composePrompts'
import type {
  CreateComposePromptInput,
  UpdateComposePromptInput,
} from '@/api/composePrompts'

// ── Workspace-scoped hooks ──

export function useComposePrompts(params?: { campaignId?: string }) {
  const { workspaceId } = useWorkspace()

  return useQuery({
    queryKey: ['compose-prompts', workspaceId, params?.campaignId],
    queryFn: () =>
      composePromptsApi.list(workspaceId, {
        campaign_id: params?.campaignId,
      }),
    enabled: !!workspaceId,
  })
}

export function useCreateComposePrompt() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: CreateComposePromptInput) =>
      composePromptsApi.create(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compose-prompts', workspaceId] })
    },
  })
}

export function useUpdateComposePrompt() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: ({
      promptId,
      data,
    }: {
      promptId: string
      data: UpdateComposePromptInput
    }) => composePromptsApi.update(workspaceId, promptId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compose-prompts', workspaceId] })
    },
  })
}

export function useDeleteComposePrompt() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (promptId: string) =>
      composePromptsApi.destroy(workspaceId, promptId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['compose-prompts', workspaceId] })
    },
  })
}

// ── Superadmin hooks ──

export function useAdminComposePrompts() {
  return useQuery({
    queryKey: ['admin', 'compose-prompts'],
    queryFn: () => adminComposePromptsApi.list(),
  })
}

export function useCreateAdminComposePrompt() {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (data: CreateComposePromptInput) =>
      adminComposePromptsApi.create(data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'compose-prompts'] })
    },
  })
}

export function useUpdateAdminComposePrompt() {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: ({
      promptId,
      data,
    }: {
      promptId: string
      data: UpdateComposePromptInput
    }) => adminComposePromptsApi.update(promptId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'compose-prompts'] })
    },
  })
}

export function useDeleteAdminComposePrompt() {
  const queryClient = useQueryClient()

  return useMutation({
    mutationFn: (promptId: string) =>
      adminComposePromptsApi.destroy(promptId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'compose-prompts'] })
    },
  })
}
