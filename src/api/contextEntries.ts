import { apiClient, unwrapResource, unwrapResources } from './client'

// ── Types ──

export type ContextKind = 'voice' | 'rule' | 'fact' | 'product' | 'audience' | 'insight'
export type ContextStatus = 'proposed' | 'active' | 'rejected' | 'retired'

/** One note Olli's agents keep about the workspace or one of its people. */
export interface ContextEntry {
  id: string
  kind: ContextKind
  title: string | null
  body: string
  status: ContextStatus
  source_type: 'setting' | 'user' | 'agent'
  source_ref: string | null
  author_id: string | null
  author_name: string | null
  created_by_id: string | null
  created_by_agent: string | null
  approved_by_id: string | null
  approved_at: string | null
  expires_at: string | null
  supersedes_id: string | null
  retired_reason: string | null
  editable: boolean
  created_at: string
}

export interface ContextEntryList {
  entries: ContextEntry[]
  proposedCount: number
}

export interface ContextEntryInput {
  kind: ContextKind
  title?: string
  body: string
  author_id?: string | null
}

// ── API ──

const base = (workspaceId: string) => `/workspaces/${workspaceId}/context_entries`

export const contextEntriesApi = {
  async list(workspaceId: string, status: 'active' | 'proposed'): Promise<ContextEntryList> {
    const response = await apiClient.get(base(workspaceId), { params: { status, per_page: 100 } })
    return {
      entries: unwrapResources<ContextEntry>(response.data.data ?? []),
      proposedCount: response.data.meta?.proposed_count ?? 0,
    }
  },

  async create(workspaceId: string, data: ContextEntryInput): Promise<ContextEntry> {
    const response = await apiClient.post(base(workspaceId), { context_entry: data })
    return unwrapResource<ContextEntry>(response.data.data)
  },

  async revise(workspaceId: string, id: string, data: { title?: string; body: string }): Promise<ContextEntry> {
    const response = await apiClient.patch(`${base(workspaceId)}/${id}`, { context_entry: data })
    return unwrapResource<ContextEntry>(response.data.data)
  },

  async retire(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`${base(workspaceId)}/${id}`)
  },

  async approve(workspaceId: string, id: string): Promise<ContextEntry> {
    const response = await apiClient.post(`${base(workspaceId)}/${id}/approve`)
    return unwrapResource<ContextEntry>(response.data.data)
  },

  async reject(workspaceId: string, id: string): Promise<ContextEntry> {
    const response = await apiClient.post(`${base(workspaceId)}/${id}/reject`)
    return unwrapResource<ContextEntry>(response.data.data)
  },

  async refreshVoice(workspaceId: string): Promise<void> {
    await apiClient.post(`${base(workspaceId)}/refresh_voice`)
  },

  /** Asks the analytics agent to update the insights from the post numbers. */
  async refreshInsights(workspaceId: string): Promise<void> {
    await apiClient.post(`${base(workspaceId)}/refresh_insights`)
  },
}
