import { apiClient, unwrapResource, unwrapResources } from './client'
import type { PaginationMeta } from '@/types'
import type { PromptMode, RunStatus, ScheduleMode, TriggerType, Writer } from '@/utils/automations'

export type FieldMap = Partial<Record<'title' | 'url' | 'summary' | 'image_url', string>>

export interface AutomationInput {
  name: string
  trigger_type: TriggerType
  rss_feed_id: string | null
  field_map: FieldMap
  studio_template_id: string | null
  campaign_id: string | null
  prompt_mode: PromptMode
  social_account_ids: string[]
  schedule_mode: ScheduleMode
  hold_for_approval: boolean
  writer: Writer
}

export interface Automation extends AutomationInput {
  id: string
  enabled: boolean
  consecutive_failures: number
  last_run_at: string | null
  created_by_id: string | null
  created_at: string
  updated_at: string
  /** The sentence (spec 7.1), from the saved steps. */
  summary: string
  /** Only for webhook automations. The secret itself is never sent back. */
  webhook_url: string | null
  has_secret: boolean
  rss_feed_name: string | null
  studio_template_name: string | null
  campaign_title: string | null
  prompt_count: number
  run_count: number
  /** What stops it being turned on, in plain words. Empty when it is ready. */
  problems: string[]
}

export interface AutomationRun {
  id: string
  automation_id: string
  test: boolean
  status: RunStatus
  title: string | null
  rss_feed_item_id: string | null
  feed_item_id: string | null
  studio_render_id: string | null
  draft_id: string | null
  calendar_event_ids: string[]
  scheduled_for: string | null
  failed_step: number | null
  failed_step_name: string | null
  error: string | null
  platforms: string[]
  image_asset_id: string | null
  created_at: string
  finished_at: string | null
}

export interface AutomationsOverview {
  total: number
  enabled: number
  runs_this_month: number
}

export interface AutomationWarning {
  code: string
  message: string
}

/** The webhook secret comes back once, from create and rotate_secret (spec 13.2 rule 6). */
export interface AutomationSaved {
  automation: Automation
  webhookSecret: string | null
  warnings: AutomationWarning[]
}

const base = (workspaceId: string) => `/workspaces/${workspaceId}/automations`

function saved(data: { data: { id: string; type: string; attributes: Omit<Automation, 'id'> }; meta?: { webhook_secret?: string; warnings?: AutomationWarning[] } }): AutomationSaved {
  return {
    automation: unwrapResource(data.data),
    webhookSecret: data.meta?.webhook_secret ?? null,
    warnings: data.meta?.warnings ?? [],
  }
}

export const automationsApi = {
  async list(workspaceId: string): Promise<{ automations: Automation[]; overview: AutomationsOverview }> {
    const response = await apiClient.get(base(workspaceId))
    return { automations: unwrapResources(response.data.data), overview: response.data.meta }
  },

  async create(workspaceId: string, input: AutomationInput): Promise<AutomationSaved> {
    const response = await apiClient.post(base(workspaceId), { automation: input })
    return saved(response.data)
  },

  async update(workspaceId: string, id: string, input: Partial<AutomationInput>): Promise<AutomationSaved> {
    const response = await apiClient.patch(`${base(workspaceId)}/${id}`, { automation: input })
    return saved(response.data)
  },

  async remove(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`${base(workspaceId)}/${id}`)
  },

  async setEnabled(workspaceId: string, id: string, enabled: boolean): Promise<Automation> {
    const response = await apiClient.post(`${base(workspaceId)}/${id}/${enabled ? 'enable' : 'disable'}`)
    return unwrapResource(response.data.data)
  },

  /** Runs the chain on the newest item (or a sample body): a draft, nothing scheduled. */
  async test(workspaceId: string, id: string): Promise<AutomationRun> {
    const response = await apiClient.post(`${base(workspaceId)}/${id}/test`)
    return unwrapResource(response.data.data)
  },

  async rotateSecret(workspaceId: string, id: string): Promise<AutomationSaved> {
    const response = await apiClient.post(`${base(workspaceId)}/${id}/rotate_secret`)
    return saved(response.data)
  },

  async runs(workspaceId: string, id: string, page = 1): Promise<{ runs: AutomationRun[]; meta?: PaginationMeta }> {
    const response = await apiClient.get(`${base(workspaceId)}/${id}/runs`, { params: { page, per_page: 10 } })
    return { runs: unwrapResources(response.data.data), meta: response.data.meta }
  },

  /** Approves a draft a held automation wrote: it is scheduled at its planned slot (spec 11.5). */
  async approveDraft(workspaceId: string, draftId: string): Promise<{ calendarEventIds: string[]; warnings: AutomationWarning[] }> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/drafts/${draftId}/approve`)
    return { calendarEventIds: response.data.data?.calendar_event_ids ?? [], warnings: response.data.meta?.warnings ?? [] }
  },
}
