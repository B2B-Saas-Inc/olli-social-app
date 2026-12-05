import { apiClient, unwrapResource, unwrapResources } from './client'

// ── Types ──

export type ComposePromptCategory =
  | 'thought_leadership'
  | 'storytelling'
  | 'engagement'
  | 'educational'
  | 'product'
  | 'custom'

export interface ComposePrompt {
  id: string
  workspace_id: string | null
  campaign_id: string | null
  title: string
  category: ComposePromptCategory
  body: string
  instructions: string | null
  variables: string[]
  is_system: boolean
  position: number
  created_at: string
  updated_at: string
}

export interface CreateComposePromptInput {
  title: string
  category: ComposePromptCategory
  body: string
  instructions?: string | null
  campaign_id?: string | null
  position?: number
}

export interface UpdateComposePromptInput extends Partial<CreateComposePromptInput> {}

// ── Workspace-scoped API ──

export const composePromptsApi = {
  async list(
    workspaceId: string,
    params?: { campaign_id?: string },
  ): Promise<ComposePrompt[]> {
    const prompts: ComposePrompt[] = []
    for (let page = 1; ; page++) {
      const { data } = await apiClient.get(`/workspaces/${workspaceId}/compose_prompts`, {
        params: { ...params, page, per_page: 100 },
      })
      const rows = data.data ?? data
      prompts.push(...(rows[0]?.attributes ? unwrapResources<ComposePrompt>(rows) : rows))
      if (page >= (data.meta?.total_pages ?? 1)) return prompts
    }
  },

  async create(
    workspaceId: string,
    data: CreateComposePromptInput,
  ): Promise<ComposePrompt> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/compose_prompts`,
      { compose_prompt: data },
    )
    if (response.data.data?.attributes) {
      return unwrapResource<ComposePrompt>(response.data.data)
    }
    return response.data.data ?? response.data
  },

  async update(
    workspaceId: string,
    promptId: string,
    data: UpdateComposePromptInput,
  ): Promise<ComposePrompt> {
    const response = await apiClient.patch(
      `/workspaces/${workspaceId}/compose_prompts/${promptId}`,
      { compose_prompt: data },
    )
    if (response.data.data?.attributes) {
      return unwrapResource<ComposePrompt>(response.data.data)
    }
    return response.data.data ?? response.data
  },

  async destroy(workspaceId: string, promptId: string): Promise<void> {
    await apiClient.delete(
      `/workspaces/${workspaceId}/compose_prompts/${promptId}`,
    )
  },
}

// ── Superadmin API ──

export const adminComposePromptsApi = {
  async list(): Promise<ComposePrompt[]> {
    const response = await apiClient.get('/admin/compose_prompts')
    if (response.data.data && Array.isArray(response.data.data) && response.data.data[0]?.attributes) {
      return unwrapResources<ComposePrompt>(response.data.data)
    }
    return response.data.data ?? response.data
  },

  async create(data: CreateComposePromptInput): Promise<ComposePrompt> {
    const response = await apiClient.post('/admin/compose_prompts', {
      compose_prompt: data,
    })
    if (response.data.data?.attributes) {
      return unwrapResource<ComposePrompt>(response.data.data)
    }
    return response.data.data ?? response.data
  },

  async update(
    promptId: string,
    data: UpdateComposePromptInput,
  ): Promise<ComposePrompt> {
    const response = await apiClient.patch(
      `/admin/compose_prompts/${promptId}`,
      { compose_prompt: data },
    )
    if (response.data.data?.attributes) {
      return unwrapResource<ComposePrompt>(response.data.data)
    }
    return response.data.data ?? response.data
  },

  async destroy(promptId: string): Promise<void> {
    await apiClient.delete(`/admin/compose_prompts/${promptId}`)
  },
}
