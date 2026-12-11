import { apiClient, unwrapResource, unwrapResources } from './client'
import type { OutsidePolicy, PostingWindow } from '@/utils/postingWindows'

export type { OutsidePolicy, PostingWindow } from '@/utils/postingWindows'

export interface PostingSettings {
  min_gap_minutes: number
  min_gap_scope: 'account' | 'workspace'
  outside_window_policy: OutsidePolicy
}

export interface PostingWindowInput {
  name: string
  start_minute: number
  end_minute: number
  days: number[]
  timing_mode: 'fixed_times' | 'spread'
  fixed_times: number[]
  max_posts: number | null
  min_gap_minutes: number | null
  platforms: string[]
  team_id: string | null
}

export interface WindowWarning {
  code: 'overlap' | 'time_outside_hours' | 'no_platforms' | 'no_days'
  message: string
  window_id?: string
}

export interface PostingSlot {
  at: string
  window_id: string
  window_name: string
}

export interface WindowsResponse {
  windows: PostingWindow[]
  settings: PostingSettings
  timeZone: string
}

const base = (workspaceId: string) => `/workspaces/${workspaceId}`

export const postingWindowsApi = {
  async list(workspaceId: string): Promise<WindowsResponse> {
    const response = await apiClient.get(`${base(workspaceId)}/posting_windows`)
    return {
      windows: unwrapResources<Omit<PostingWindow, 'id'>>(response.data.data),
      settings: response.data.meta.settings,
      timeZone: response.data.meta.time_zone,
    }
  },

  async create(workspaceId: string, input: PostingWindowInput): Promise<{ window: PostingWindow; warnings: WindowWarning[] }> {
    const response = await apiClient.post(`${base(workspaceId)}/posting_windows`, { posting_window: input })
    return { window: unwrapResource(response.data.data), warnings: response.data.meta?.warnings ?? [] }
  },

  async update(workspaceId: string, id: string, input: Partial<PostingWindowInput>): Promise<{ window: PostingWindow; warnings: WindowWarning[] }> {
    const response = await apiClient.patch(`${base(workspaceId)}/posting_windows/${id}`, { posting_window: input })
    return { window: unwrapResource(response.data.data), warnings: response.data.meta?.warnings ?? [] }
  },

  async remove(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`${base(workspaceId)}/posting_windows/${id}`)
  },

  async updateSettings(workspaceId: string, input: Partial<PostingSettings>): Promise<PostingSettings> {
    const response = await apiClient.patch(`${base(workspaceId)}/posting_settings`, { posting_settings: input })
    return response.data.data.attributes
  },

  async slots(workspaceId: string, params: { from: string; to: string; social_account_ids?: string[] }): Promise<PostingSlot[]> {
    const response = await apiClient.get(`${base(workspaceId)}/posting_slots`, { params })
    return response.data.data
  },

  async next(workspaceId: string, socialAccountIds: string[]): Promise<PostingSlot | null> {
    const response = await apiClient.get(`${base(workspaceId)}/posting_slots/next`, { params: { social_account_ids: socialAccountIds } })
    return response.data.data
  },
}
