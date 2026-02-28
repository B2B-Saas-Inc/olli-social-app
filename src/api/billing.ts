import { apiClient, unwrapResources } from './client'
import type { BillingInfo, Invoice, PaginationMeta } from '@/types'

export const billingApi = {
  async getBillingInfo(workspaceId: string): Promise<BillingInfo> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/billing`)
    return response.data.data
  },

  async checkout(workspaceId: string, priceId: string): Promise<{ url: string }> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/billing/checkout`, {
      price_id: priceId,
    })
    return { url: response.data.data?.checkout_url }
  },

  async portal(workspaceId: string): Promise<{ url: string }> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/billing/portal`)
    return { url: response.data.data?.portal_url }
  },

  async startTrial(workspaceId: string, priceId: string): Promise<void> {
    await apiClient.post(`/workspaces/${workspaceId}/billing/trial`, { price_id: priceId })
  },

  async listInvoices(workspaceId: string): Promise<{ invoices: Invoice[]; meta?: PaginationMeta }> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/billing/invoices`)
    return {
      invoices: unwrapResources(response.data.data || []),
      meta: response.data.meta,
    }
  },
}

