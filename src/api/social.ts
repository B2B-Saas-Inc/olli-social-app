import { apiClient } from './client'
import type { SocialPost, SocialAnalytics, PostFilters, PaginationMeta } from '@/types'

export const socialApi = {
  async listPosts(
    workspaceId: string,
    filters?: PostFilters
  ): Promise<{ posts: SocialPost[]; meta: PaginationMeta }> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/social/posts`, {
      params: filters,
    })
    return {
      posts: response.data.data || response.data.posts || [],
      meta: response.data.meta || { page: 1, per_page: 25, total_count: 0, total_pages: 0 },
    }
  },

  async getPost(workspaceId: string, postId: string): Promise<SocialPost> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/social/posts/${postId}`)
    return response.data.data || response.data
  },

  async getAnalytics(workspaceId: string, period?: string): Promise<SocialAnalytics> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/social/analytics`, {
      params: { period },
    })
    return response.data.data || response.data
  },
}
