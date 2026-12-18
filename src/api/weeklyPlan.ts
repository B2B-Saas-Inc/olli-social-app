import { apiClient } from './client'
import type { AgentNetwork, AgentRunStatus } from './agentRuns'

/** How far one planned post has got. */
export type PlannedPostState =
  | 'writing' | 'waiting' | 'approved' | 'turned_down' | 'drafted' | 'needs_detail' | 'removed' | 'not_written'

export interface PlannedPost {
  platform: AgentNetwork
  goal: string
  angle: string
  reason: string
  campaign_id: string | null
  draft_id: string | null
  question: string | null
  state: PlannedPostState
}

/** A week Olli planned for the reader. */
export interface WeeklyPlan {
  id: string
  week_of: string
  status: AgentRunStatus
  summary: string | null
  skipped: string | null
  error: string | null
  created_at: string
  posts: PlannedPost[]
}

export interface WeeklyPlanSettings {
  enabled: boolean
  posts: number
  /** Empty: every network the reader can post to. */
  platforms: AgentNetwork[]
}

export interface WeeklyPlanView {
  settings: WeeklyPlanSettings
  available_platforms: AgentNetwork[]
  /** The Monday of this week, where the workspace is. */
  week_of: string
  next_plan_at: string
  can_start: boolean
  /** The reader's latest plan, of any week. */
  plan: WeeklyPlan | null
}

/** The signed-in person's own weekly plan. */
export const weeklyPlanApi = {
  async get(workspaceId: string): Promise<WeeklyPlanView> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/weekly_plan`)
    return response.data.data
  },

  async update(workspaceId: string, settings: Partial<WeeklyPlanSettings>): Promise<WeeklyPlanView> {
    const response = await apiClient.patch(`/workspaces/${workspaceId}/weekly_plan`, settings)
    return response.data.data
  },

  async start(workspaceId: string): Promise<WeeklyPlanView> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/weekly_plan/start`)
    return response.data.data
  },
}
