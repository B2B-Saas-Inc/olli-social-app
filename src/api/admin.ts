import { apiClient, unwrapResource, unwrapResources } from './client'
import type { User, Workspace, SubscriptionPlan, PaginationMeta } from '@/types'
import type {
  WorkspaceDetail, UserDetail, AdminNotification,
  DeliveryStats, AIDashboardData, AIConfig, AITestResult,
  FeatureFlagDetail, FeatureFlagSummary, AuditLogEntry, PromptEval, GatedPrompt
} from '@/types/admin'

export const adminApi = {
  // ── Workspaces ──

  async listWorkspaces(params?: { page?: number; per_page?: number; search?: string; suspended?: string; active?: string }): Promise<{ workspaces: Workspace[]; meta?: PaginationMeta }> {
    const response = await apiClient.get('/admin/workspaces', { params: { ...params, q: params?.search } })
    return {
      workspaces: unwrapResources<Omit<Workspace, 'id'>>(response.data.data || []),
      meta: response.data.meta,
    }
  },

  async getWorkspace(id: string): Promise<Workspace> {
    const response = await apiClient.get(`/admin/workspaces/${id}`)
    return unwrapResource(response.data.data)
  },

  async getWorkspaceDetail(id: string): Promise<WorkspaceDetail> {
    const response = await apiClient.get(`/admin/workspaces/${id}`)
    const d = response.data.data
    return { id: d.id, ...d.attributes }
  },

  async updateWorkspace(id: string, data: Record<string, unknown>): Promise<Workspace> {
    const response = await apiClient.put(`/admin/workspaces/${id}`, { workspace: data })
    return unwrapResource(response.data.data)
  },

  async suspendWorkspace(id: string, reason?: string): Promise<void> {
    await apiClient.post(`/admin/workspaces/${id}/suspend`, { reason })
  },

  async unsuspendWorkspace(id: string): Promise<void> {
    await apiClient.post(`/admin/workspaces/${id}/unsuspend`)
  },

  async destroyWorkspace(id: string): Promise<void> {
    await apiClient.delete(`/admin/workspaces/${id}`)
  },

  async impersonateWorkspace(id: string, userId?: string): Promise<{ token: string; user: User; workspace_id: string; expires_at: string }> {
    const body: Record<string, unknown> = {}
    if (userId) body.user_id = userId
    const response = await apiClient.post(`/admin/workspaces/${id}/impersonate`, body)
    return response.data
  },

  async updateWorkspaceSubscription(id: string, planId: string, userCount?: number): Promise<void> {
    const body: Record<string, unknown> = { plan_id: planId }
    if (userCount !== undefined) body.user_count = userCount
    await apiClient.patch(`/admin/workspaces/${id}/update_subscription`, body)
  },

  // ── Users ──

  async listUsers(params?: { page?: number; per_page?: number; search?: string; superadmin?: string; disabled?: string }): Promise<{ users: User[]; meta?: PaginationMeta }> {
    const response = await apiClient.get('/admin/users', { params: { ...params, q: params?.search } })
    return {
      users: unwrapResources(response.data.data),
      meta: response.data.meta,
    }
  },

  async getUser(id: string): Promise<User> {
    const response = await apiClient.get(`/admin/users/${id}`)
    return unwrapResource(response.data.data)
  },

  async getUserDetail(id: string): Promise<UserDetail> {
    const response = await apiClient.get(`/admin/users/${id}`)
    const d = response.data.data
    return { id: d.id, ...d.attributes }
  },

  async updateUser(id: string, data: Record<string, unknown>): Promise<User> {
    const response = await apiClient.put(`/admin/users/${id}`, { user: data })
    return unwrapResource(response.data.data)
  },

  async destroyUser(id: string): Promise<void> {
    await apiClient.delete(`/admin/users/${id}`)
  },

  async disableUser(id: string): Promise<void> {
    await apiClient.post(`/admin/users/${id}/disable`)
  },

  async enableUser(id: string): Promise<void> {
    await apiClient.post(`/admin/users/${id}/enable`)
  },

  async resetUserPassword(id: string): Promise<void> {
    await apiClient.post(`/admin/users/${id}/reset_password`)
  },

  async toggleSuperadmin(id: string): Promise<void> {
    await apiClient.post(`/admin/users/${id}/toggle_superadmin`)
  },

  async addUserToWorkspace(userId: string, workspaceId: string, role: string): Promise<void> {
    await apiClient.post(`/admin/users/${userId}/add_to_workspace`, { workspace_id: workspaceId, role })
  },

  async updateUserMembership(userId: string, workspaceId: string, data: { role?: string; status?: string }): Promise<void> {
    await apiClient.patch(`/admin/users/${userId}/update_membership`, { workspace_id: workspaceId, ...data })
  },

  async removeUserFromWorkspace(userId: string, workspaceId: string): Promise<void> {
    await apiClient.delete(`/admin/users/${userId}/remove_from_workspace`, { data: { workspace_id: workspaceId } })
  },

  // ── Subscription Plans ──

  async listPlans(): Promise<SubscriptionPlan[]> {
    const response = await apiClient.get('/admin/subscription_plans')
    return unwrapResources(response.data.data)
  },

  async createPlan(data: Record<string, unknown>): Promise<SubscriptionPlan> {
    const response = await apiClient.post('/admin/subscription_plans', { subscription_plan: data })
    return unwrapResource(response.data.data)
  },

  async updatePlan(id: string, data: Record<string, unknown>): Promise<SubscriptionPlan> {
    const response = await apiClient.put(`/admin/subscription_plans/${id}`, { subscription_plan: data })
    return unwrapResource(response.data.data)
  },

  // ── Notifications ──

  async listAdminNotifications(): Promise<{ notifications: AdminNotification[]; delivery_stats: DeliveryStats }> {
    const response = await apiClient.get('/admin/notifications')
    return {
      notifications: response.data.data || [],
      delivery_stats: response.data.delivery_stats,
    }
  },

  async sendAnnouncement(data: { title: string; message: string; target: 'all' | string[]; channels: string[] }): Promise<void> {
    await apiClient.post('/admin/notifications', data)
  },

  async getNotificationStats(): Promise<Record<string, unknown>> {
    const response = await apiClient.get('/admin/notifications/stats')
    return response.data.data
  },

  // ── AI Dashboard ──

  async getAIDashboard(): Promise<AIDashboardData> {
    const response = await apiClient.get('/admin/ai_dashboard')
    return response.data.data
  },

  async getWorkspaceAIUsage(workspaceId: string): Promise<Record<string, unknown>> {
    const response = await apiClient.get('/admin/ai_dashboard/workspace_usage', { params: { workspace_id: workspaceId } })
    return response.data.data
  },

  // ── AI Config ──

  async getAIConfig(): Promise<AIConfig> {
    const response = await apiClient.get('/admin/ai_config')
    return response.data.data
  },

  async updateAIConfig(data: Partial<AIConfig>): Promise<void> {
    await apiClient.patch('/admin/ai_config', data)
  },

  async testAIConfig(): Promise<AITestResult> {
    const response = await apiClient.post('/admin/ai_config/test')
    return response.data.data
  },

  async getAIModels(provider: string): Promise<string[]> {
    const response = await apiClient.get('/admin/ai_config/models', { params: { provider } })
    return response.data.data || []
  },

  async getAIModelCatalog(): Promise<{ models: Record<string, string[]>; providers: string[] }> {
    const response = await apiClient.get('/admin/ai_config/catalog')
    return response.data.data || { models: {}, providers: [] }
  },

  async resetAIConfig(): Promise<{ cleared_keys: string[] }> {
    const response = await apiClient.post('/admin/ai_config/reset')
    return response.data.data || { cleared_keys: [] }
  },

  async getAIPrompts(): Promise<{ prompts: Record<string, { value: string; source: string }>; posthog_configured: boolean }> {
    const response = await apiClient.get('/admin/ai_config/prompts')
    return { prompts: response.data.data || {}, posthog_configured: response.data.posthog_configured || false }
  },

  async updateAIPrompts(data: Record<string, string>): Promise<void> {
    await apiClient.patch('/admin/ai_config/update_prompts', data)
  },

  // ── Writer prompt evals ──

  async listPromptEvals(): Promise<{ evals: PromptEval[]; prompts: GatedPrompt[] }> {
    const response = await apiClient.get('/admin/prompt_evals')
    return { evals: response.data.data || [], prompts: response.data.prompts || [] }
  },

  async startPromptEval(promptName: string, version?: number): Promise<PromptEval> {
    const response = await apiClient.post('/admin/prompt_evals', { prompt_name: promptName, version })
    return response.data.data
  },

  async acceptPromptEval(id: string): Promise<PromptEval> {
    const response = await apiClient.post(`/admin/prompt_evals/${id}/accept`)
    return response.data.data
  },

  // ── Feature Flags ──

  async listFeatureFlags(): Promise<FeatureFlagSummary[]> {
    const response = await apiClient.get('/admin/feature_flags')
    return unwrapResources<Omit<FeatureFlagSummary, 'id'>>(response.data.data || [])
  },

  async getFeatureFlag(id: string): Promise<FeatureFlagDetail> {
    const response = await apiClient.get(`/admin/feature_flags/${id}`)
    const d = response.data.data
    return { id: d.id, ...d.attributes }
  },

  async createFeatureFlag(data: { name: string; description?: string; enabled: boolean; percentage?: number }): Promise<void> {
    await apiClient.post('/admin/feature_flags', data)
  },

  async updateFeatureFlag(id: string, data: { enabled?: boolean; percentage?: number; description?: string }): Promise<void> {
    await apiClient.patch(`/admin/feature_flags/${id}`, data)
  },

  async destroyFeatureFlag(id: string): Promise<void> {
    await apiClient.delete(`/admin/feature_flags/${id}`)
  },

  async getFeatureFlagAuditLog(flagId: string): Promise<AuditLogEntry[]> {
    const response = await apiClient.get(`/admin/feature_flags/${flagId}/audit_log`)
    return response.data.data || []
  },

  // ── Audit Logs ──

  async listAuditLogs(params?: { page?: number; per_page?: number; admin_id?: string; action_type?: string }): Promise<{ logs: AuditLogEntry[]; meta?: PaginationMeta }> {
    const response = await apiClient.get('/admin/audit_logs', { params })
    return {
      logs: unwrapResources<Omit<AuditLogEntry, 'id'>>(response.data.data || []),
      meta: response.data.meta,
    }
  },
}
