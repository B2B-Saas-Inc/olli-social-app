import { apiClient } from './client'
import type { Conversation, Message } from '@/types'

function transformConversation(raw: any): Conversation {
  const participant = raw.participants?.[0] || {}
  return {
    id: raw.id,
    participants: [{
      name: participant.display_name || participant.name || 'Unknown',
      avatar_url: participant.avatar_url,
      linkedin_url: participant.linkedin_id
        ? `https://www.linkedin.com/in/${participant.linkedin_id}`
        : undefined,
    }],
    last_message: raw.last_message?.content || raw.last_message || '',
    last_message_at: raw.last_message?.sent_at || raw.last_activity_at || new Date().toISOString(),
    unread_count: raw.unread_count || 0,
  }
}

function transformMessage(raw: any): Message {
  return {
    id: raw.id,
    sender: {
      name: typeof raw.sender === 'string' ? raw.sender : raw.sender?.name || 'Unknown',
    },
    content: raw.content || '',
    sent_at: raw.sent_at || new Date().toISOString(),
  }
}

export const inboxApi = {
  async listConversations(workspaceId: string): Promise<{ conversations: Conversation[] }> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/integrations/linkedin/messaging`
    )
    const raw = response.data.data?.conversations || response.data.conversations || []
    return { conversations: raw.map(transformConversation) }
  },

  async getConversation(
    workspaceId: string,
    conversationId: string
  ): Promise<{ conversation: null; messages: Message[] }> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/integrations/linkedin/messaging/${conversationId}/messages`
    )
    const raw = response.data.data?.messages || response.data.messages || []
    return { conversation: null, messages: raw.map(transformMessage) }
  },

  async replyToConversation(
    workspaceId: string,
    conversationId: string,
    message: string
  ): Promise<{ message: Message }> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/integrations/linkedin/messaging/${conversationId}/reply`,
      { message }
    )
    const raw = response.data.data?.message || response.data.message || {}
    return { message: transformMessage(raw) }
  },

  async createConversation(
    workspaceId: string,
    data: { recipient_linkedin_id: string; message: string }
  ): Promise<{ conversation: Conversation }> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/integrations/linkedin/messaging`,
      data
    )
    const raw = response.data.data?.conversation || response.data.conversation || {}
    return { conversation: transformConversation(raw) }
  },
}
