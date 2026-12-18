import { apiClient } from './client'

export type ImportSource = 'slack' | 'google'

export interface DirectoryPerson {
  email: string
  name: string
  photo_url: string | null
}

// The people a directory lists who could join, and those left out, counted
// by reason (bot, guest, deactivated, suspended, archived, member, invited, no_email).
export interface DirectoryList {
  source: ImportSource
  people: DirectoryPerson[]
  skipped: Record<string, number>
  truncated: boolean
}

export interface SeatBilling {
  quantity: number
  current_quantity: number
  included: number
  extra_seats: number
  added_seats: number
  seat_price_cents: number
  currency: string
  interval: 'month' | 'year' | null
  credit_cents: number
  charge_cents: number
  due_today_cents: number
  new_total_cents: number
  renews_at: string | null
  proration_date: number
}

export interface ImportPreview {
  people: { invitable: string[]; skipped: { email: string; reason: string }[] }
  seats: {
    held: number
    adding: number
    needed: number
    cap: number | null
    included: number | null
    enough: boolean
    refusal: string | null
  }
  billing: SeatBilling | null
}

export interface ImportInput {
  source: ImportSource
  emails: string[]
  role: 'member' | 'admin'
  quantity?: number
  proration_date?: number
}

const base = (workspaceId: string) => `/workspaces/${workspaceId}/member_import`

export const memberImportApi = {
  async slack(workspaceId: string): Promise<DirectoryList> {
    const response = await apiClient.get(`${base(workspaceId)}/slack`)
    return response.data.data
  },

  async googleAuthorizeUrl(workspaceId: string): Promise<string> {
    const response = await apiClient.get(`${base(workspaceId)}/google/authorize`)
    return response.data.data.authorize_url
  },

  async google(workspaceId: string, importId: string): Promise<DirectoryList> {
    const response = await apiClient.get(`${base(workspaceId)}/google/${encodeURIComponent(importId)}`)
    return response.data.data
  },

  async preview(workspaceId: string, emails: string[]): Promise<ImportPreview> {
    const response = await apiClient.post(`${base(workspaceId)}/preview`, { emails })
    return response.data.data
  },

  async confirm(workspaceId: string, input: ImportInput): Promise<{ invited: string[] }> {
    const response = await apiClient.post(base(workspaceId), input)
    return response.data.data
  },
}
