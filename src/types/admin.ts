// Admin-specific types extending the base types

export interface WorkspaceDetail {
  id: string
  name: string
  slug: string
  logo_url: string | null
  description: string | null
  domain: string | null
  domain_verified: boolean
  health_score: number | null
  settings: Record<string, unknown>
  suspended: boolean
  suspended_at: string | null
  suspended_by: string | null
  suspension_reason: string | null
  created_at: string
  updated_at: string
  active_member_count: number
  owner: {
    id: string
    email: string
    display_name: string | null
    photo_url: string | null
  } | null
  members: WorkspaceMember[]
  subscription: WorkspaceSubscriptionDetail | null
  integrations: IntegrationSummary[]
  ai_usage: {
    tokens_this_month: number
    cost_cents_this_month: number
    requests_this_month: number
  }
  recent_invoices: InvoiceSummary[]
}

export interface WorkspaceMember {
  id: string
  email: string
  display_name: string | null
  photo_url: string | null
  role: string
  joined_at: string
}

export interface WorkspaceSubscriptionDetail {
  id: string
  plan_name: string | null
  plan_id: string | null
  status: string
  stripe_customer_id: string | null
  stripe_subscription_id: string | null
  current_period_end: string | null
  manual_override: boolean
  user_count: number
  price_per_user_cents: number
}

export interface IntegrationSummary {
  id: string
  platform: string
  status: string
  connected_at: string
  connected_by: string | null
}

export interface InvoiceSummary {
  id: string
  stripe_invoice_id: string | null
  amount_cents: number
  status: string | null
  period_start: string | null
  period_end: string | null
  paid_at: string | null
  invoice_url: string | null
  created_at: string
}

export interface UserDetail {
  id: string
  email: string
  display_name: string | null
  photo_url: string | null
  superadmin: boolean
  confirmed: boolean
  confirmed_at: string | null
  disabled: boolean
  disabled_at: string | null
  sign_in_count: number | null
  current_sign_in_at: string | null
  last_sign_in_at: string | null
  created_at: string
  updated_at: string
  memberships: UserMembership[]
  ai_usage_30d: {
    total_tokens: number
    total_cost_cents: number
    total_requests: number
    by_feature: { feature: string; tokens: number; cost_cents: number }[]
  }
  recent_activity: AuditLogEntry[]
  recent_tickets: { id: string; subject: string; status: string; created_at: string }[]
}

export interface UserMembership {
  id: string
  workspace_id: string
  workspace_name: string | null
  workspace_slug: string | null
  role: string
  status: string
  joined_at: string
}

export interface AdminSupportTicket {
  id: string
  subject: string
  status: string
  priority: number
  workspace_id: string
  workspace_name: string | null
  user_id: string
  user_email: string | null
  user_display_name: string | null
  user_photo_url?: string | null
  assigned_to_id: string | null
  message_count: number
  messages?: TicketMessage[]
  created_at: string
  updated_at: string
}

export interface TicketMessage {
  id: string
  body: string
  user_id: string
  user_email: string | null
  user_display_name: string | null
  user_photo_url: string | null
  created_at: string
}

export interface AdminNotification {
  id: string
  title: string
  body: string | null
  notification_type: string
  workspace_id: string
  workspace_name: string | null
  user_email: string | null
  read: boolean
  created_at: string
}

export interface DeliveryStats {
  total_sent: number
  in_app_sent: number
  read_count: number
  read_rate: number
  announcements_sent: number
}

export interface AIDashboardData {
  summary: {
    total_tokens_this_month: number
    total_cost_cents_this_month: number
    total_requests_this_month: number
    avg_tokens_per_request: number
    avg_cost_per_request_cents: number
  }
  by_model: { model: string; tokens: number; cost_cents: number; requests: number }[]
  by_feature: { feature: string; tokens: number; cost_cents: number; requests: number }[]
  top_workspaces: { workspace_id: string; workspace_name: string; tokens: number; cost_cents: number; requests: number }[]
  daily_trend: { date: string; tokens: number; cost_cents: number; requests: number }[]
}

export interface AIConfig {
  primary_provider: string
  primary_model: string
  primary_configured: boolean
  fallback_provider: string
  fallback_model: string
  fallback_configured: boolean
  fallback_enabled: boolean
  rate_limit_rpm: number
  rate_limit_tpm: number
  status: string
  posthog_prompts_configured?: boolean
}

export interface AITestResult {
  success: boolean
  provider: string
  model: string
  latency_ms: number
  response_preview?: string
  error?: string
}

// A flag as the admin list shows it.
export interface FeatureFlagSummary {
  id: string
  name: string
  enabled: boolean
  description: string | null
  percentage: number | null
}

export interface FeatureFlagDetail extends FeatureFlagSummary {
  posthog_url?: string | null
  gate_values: Record<string, unknown>
  workspace_overrides: {
    id: string
    workspace_id: string
    workspace_name: string | null
    enabled: boolean
    created_at: string
  }[]
  audit_log: AuditLogEntry[]
}

export interface AuditLogEntry {
  id: string
  action: string
  resource_type: string
  resource_id: string
  changes: Record<string, unknown>
  admin_id: string
  admin_email?: string
  admin_name?: string
  created_at: string
}


export type PromptEvalStatus = 'running' | 'passed' | 'failed' | 'accepted' | 'errored'

export interface PromptEvalSide {
  failed: number
  asked: number
  mean_rank: number | null
}

export interface PromptEvalSummary {
  cases?: number
  baseline?: PromptEvalSide
  candidate?: PromptEvalSide
  preference?: number | null
  passed?: boolean
  reasons?: string[]
}

export interface PromptEval {
  id: string
  prompt_name: string
  version: number
  baseline_version: number | null
  status: PromptEvalStatus
  summary: PromptEvalSummary
  cases_count: number
  cost_usd: number
  error: string | null
  started_by: string | null
  accepted_by: string | null
  accepted_at: string | null
  finished_at: string | null
  created_at: string
}

export interface GatedPrompt {
  name: string
  released_version: number | null
  served_version: number | null
}
