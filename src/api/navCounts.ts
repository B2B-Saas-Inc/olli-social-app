import { apiClient } from './client'

export interface NavCounts {
  /** The caller's own drafts with no publish time. */
  drafts_unscheduled: number
  /** Recent amplification requests from others that the caller has not joined. */
  amplification_open: number
  /** Drafts waiting for the caller's decision: their own agent drafts, and for an admin every waiting draft. */
  approvals_waiting?: number
}

export const navCountsApi = {
  async get(workspaceId: string): Promise<NavCounts> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/me/nav_counts`)
    return response.data.data.attributes
  },
}
