import { apiClient, unwrapResource, unwrapResources } from './client'
import type { ActionTarget, GoalKind, GoalPeriod } from '@/utils/goals'

// Personal goals, the weekly streak and next actions (spec 9, 12.4). The API
// answers only for the signed-in person; nobody else can read them.

export interface GoalInput {
  kind: GoalKind
  target: number
  period: GoalPeriod
}

export interface Goal extends GoalInput {
  id: string
  /** "Publish 2 posts a week". */
  sentence: string
  progress: number
  met: boolean
  /** Less done than the share of the period gone. */
  behind: boolean
  /** Whole days left after today. */
  days_left: number
  period_starts_at: string
  period_ends_at: string
  /** What counted: "Dec 8 and Dec 9 counted. The week ends Sunday." */
  detail: string
  /** One useful hint, for join goals: "One request is open now." */
  hint: string | null
  created_at: string
}

export interface Streak {
  current_weeks: number
  longest_weeks: number
  this_week_counted: boolean
  week_ends_at: string
  /** Twelve weeks, oldest first; the last is this week. */
  weeks: { starts_on: string; posted: boolean }[]
  helper: string
}

export interface NextAction {
  id: string
  title: string
  reason: string
  cta_label: string
  target: ActionTarget
  points_hint: string | null
}

export interface ReadyItem {
  id: string
  url: string
  title: string | null
  body_text: string
  site_name: string | null
  image_path: string | null
  source_type: 'company_post' | 'member_post' | 'rss_item' | 'clip'
  pinned: boolean
  approved_at: string | null
}

export interface Dashboard {
  needs_attention: {
    failed_posts: { id: string; platform: string; content: string; error: string | null; failed_at: string }[]
    drafts: { count: number; newest_saved_at: string | null }
    open_requests: { id: string; platform: string; content: string; submitted_by: string | null; created_at: string }[]
  }
  next_action: NextAction | null
  streak: Streak
  goals: Goal[]
  ready_to_share: ReadyItem[]
  last_30_days: { content_published: number; active_campaigns: number; active_members: number }
}

const me = (workspaceId: string) => `/workspaces/${workspaceId}/me`

export const goalsApi = {
  async list(workspaceId: string): Promise<Goal[]> {
    const response = await apiClient.get(`${me(workspaceId)}/goals`)
    return unwrapResources(response.data.data)
  },

  async create(workspaceId: string, goal: GoalInput): Promise<Goal> {
    const response = await apiClient.post(`${me(workspaceId)}/goals`, { goal })
    return unwrapResource(response.data.data)
  },

  async update(workspaceId: string, id: string, goal: Partial<Omit<GoalInput, 'kind'>>): Promise<Goal> {
    const response = await apiClient.patch(`${me(workspaceId)}/goals/${id}`, { goal })
    return unwrapResource(response.data.data)
  },

  /** Removes the goal from the list (it is archived). */
  async remove(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`${me(workspaceId)}/goals/${id}`)
  },

  async streak(workspaceId: string): Promise<Streak> {
    const response = await apiClient.get(`${me(workspaceId)}/streak`)
    return response.data.data.attributes
  },

  async nextActions(workspaceId: string): Promise<NextAction[]> {
    const response = await apiClient.get(`${me(workspaceId)}/next_actions`)
    return unwrapResources(response.data.data)
  },

  async dashboard(workspaceId: string): Promise<Dashboard> {
    const response = await apiClient.get(`${me(workspaceId)}/dashboard`)
    return response.data.data.attributes
  },
}
