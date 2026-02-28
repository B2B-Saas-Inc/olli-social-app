import { apiClient } from './client'
import type { Conversation, Message } from '@/types'

export const inboxApi = {
  async listConversations(workspaceId: string): Promise<{ conversations: Conversation[] }> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/inbox/conversations`)
    return {
      conversations: response.data.data || response.data.conversations || [],
    }
  },

  async getConversation(
    workspaceId: string,
    conversationId: string
  ): Promise<{ conversation: Conversation; messages: Message[] }> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/inbox/conversations/${conversationId}`
    )
    return {
      conversation: response.data.conversation,
      messages: response.data.messages || [],
    }
  },

  async replyToConversation(
    workspaceId: string,
    conversationId: string,
    message: string
  ): Promise<{ message: Message }> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/inbox/conversations/${conversationId}/messages`,
      { message: { content: message } }
    )
    return { message: response.data.message || response.data }
  },

  async createConversation(
    workspaceId: string,
    data: { recipient_linkedin_id: string; message: string }
  ): Promise<{ conversation: Conversation }> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/inbox/conversations`,
      { conversation: data }
    )
    return { conversation: response.data.conversation || response.data }
  },
}
