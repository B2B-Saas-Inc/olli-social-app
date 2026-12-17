import { apiClient } from './client'
import type { AvatarChatResponse, AvatarConversation, AvatarMessage } from '@/types'
import {
  readAgentRunIds,
  readConversationList,
  readTranscript,
  recordingFilename,
  recordingType,
} from '@/utils/avatarResponses'

export const avatarApi = {
  async chat(
    workspaceId: string,
    data: { message: string; conversation_id?: string; client_turn_id?: string }
  ): Promise<AvatarChatResponse & { message_id: string; agent_run_ids: string[] }> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/avatar/chat`, data)
    const { message, conversation, agent_run_ids } = response.data.data
    return {
      message_id: message.id,
      agent_run_ids: readAgentRunIds(agent_run_ids),
      content: message.content,
      conversation_id: conversation.id,
      metadata: {
        duration: 0,
        confidence: 1,
        timestamp: message.created_at,
        actions_executed: 0,
      },
    }
  },

  async listConversations(
    workspaceId: string
  ): Promise<{ conversations: AvatarConversation[] }> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/ai/avatar/conversations`)
    // Backend returns { data: [{ id, title, updated_at }] }
    return { conversations: readConversationList(response.data) }
  },

  async getConversation(
    workspaceId: string,
    conversationId: string
  ): Promise<{ conversation: AvatarConversation; messages: AvatarMessage[] }> {
    const response = await apiClient.get(
      `/workspaces/${workspaceId}/ai/avatar/conversations/${conversationId}`
    )
    // Backend returns { data: { conversation: { ..., messages: [...] } } }
    const payload = response.data.data?.conversation || response.data.data || {}
    return {
      conversation: payload,
      messages: payload.messages || [],
    }
  },

  async deleteConversation(workspaceId: string, conversationId: string): Promise<void> {
    await apiClient.delete(
      `/workspaces/${workspaceId}/ai/avatar/conversations/${conversationId}`
    )
  },

  async synthesizeVoice(workspaceId: string, text: string): Promise<Blob> {
    const response = await apiClient.post(
      `/workspaces/${workspaceId}/ai/voice/synthesize`,
      { text },
      { responseType: 'blob' }
    )
    return response.data
  },

  async transcribeVoice(workspaceId: string, audioBlob: Blob): Promise<{ text: string }> {
    const formData = new FormData()
    // Send the recorder's real format; Safari records MP4, not WebM.
    const file = new File([audioBlob], recordingFilename(audioBlob.type), {
      type: recordingType(audioBlob.type),
    })
    formData.append('audio', file)
    // The client defaults to JSON, which would make axios serialize the form;
    // multipart lets the browser set the boundary.
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/voice/transcribe`, formData, {
      headers: { 'Content-Type': 'multipart/form-data' },
    })
    // Backend returns { data: { text, language } }
    return { text: readTranscript(response.data) }
  },
}
