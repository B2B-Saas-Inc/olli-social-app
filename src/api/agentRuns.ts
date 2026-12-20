import { apiClient, unwrapResource, unwrapResources } from './client'

export type AgentRunStatus = 'queued' | 'running' | 'succeeded' | 'failed' | 'halted'
export type AgentNetwork = 'linkedin' | 'twitter' | 'facebook' | 'instagram' | 'threads' | 'bluesky'

/** What a person asks the agents for: one draft per author and network. */
export interface AgentBrief {
  goal: string
  platforms: AgentNetwork[]
  sources?: Array<{ url?: string; text?: string }>
  author_ids?: string[]
  campaign_id?: string
  angle?: string
  /** A Studio image for the posts: Olli designs one, or fills a template. Absent means none. */
  image?: AgentImage
}

export type AgentImage = { mode: 'freeform' } | { mode: 'template'; template_id: string }

/** How the image for a run's posts went. */
export interface AgentRunImage {
  mode: 'freeform' | 'template'
  template_id?: string
  status: 'added' | 'failed' | 'skipped'
  error?: string
}

export interface AgentRunDraft {
  draft_id: string
  author_id: string
  platform: AgentNetwork
  writer_run_id: string
  rank: number | null
  /** The Library image attached to the draft, when the brief asked for one. */
  asset_id?: string
}

export interface AgentRunOutput {
  summary: string
  drafts: AgentRunDraft[]
  needs_detail: Array<{ author_id: string; platform: AgentNetwork; question: string }>
  missing: Array<{ author_id: string; platform: AgentNetwork }>
  image?: AgentRunImage | null
}

export interface AgentRunStep {
  id: string
  agent: string
  status: AgentRunStatus
  error: string | null
  platform: AgentNetwork | null
  author_id: string | null
  created_at?: string
}

export interface AgentRun {
  id: string
  agent: string
  status: AgentRunStatus
  input: AgentBrief
  output: AgentRunOutput | Record<string, never>
  error: string | null
  created_at: string
  finished_at: string | null
  steps?: AgentRunStep[]
  /** Author names by id (run detail only). */
  authors?: Record<string, string>
  /** Each saved draft's text as it is now, by draft id (run detail only). */
  draft_texts?: Record<string, string>
  /** Each saved draft's image as it is now, by draft id (run detail only). */
  draft_images?: Record<string, { asset_id: string; url: string | null; alt_text: string | null }>
}

/** The networks the writer agents cover (Platforms on the server), in its order. */
export const NETWORK_NAMES: Record<AgentNetwork, string> = {
  linkedin: 'LinkedIn', twitter: 'X', facebook: 'Facebook', instagram: 'Instagram', threads: 'Threads', bluesky: 'Bluesky',
}

export const isFinished = (run?: Pick<AgentRun, 'status'>) =>
  !!run && run.status !== 'queued' && run.status !== 'running'

const base = (workspaceId: string) => `/workspaces/${workspaceId}/agent_runs`

export const agentRunsApi = {
  async list(workspaceId: string): Promise<AgentRun[]> {
    const response = await apiClient.get(base(workspaceId), { params: { per_page: 10 } })
    return unwrapResources<AgentRun>(response.data.data ?? [])
  },

  async get(workspaceId: string, id: string): Promise<AgentRun> {
    const response = await apiClient.get(`${base(workspaceId)}/${id}`)
    return unwrapResource<AgentRun>(response.data.data)
  },

  async create(workspaceId: string, brief: AgentBrief): Promise<AgentRun> {
    const response = await apiClient.post(base(workspaceId), { brief })
    return unwrapResource<AgentRun>(response.data.data)
  },
}
