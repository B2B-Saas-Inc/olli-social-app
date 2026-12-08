# frozen_string_literal: true

module Recurring
  # Applies each plan's avatar conversation retention window. History already
  # hides expired threads on read; this marks them deleted so the stored status
  # agrees.
  class ExpireAiConversationsJob < ApplicationJob
    queue_as :low_priority

    def perform
      Workspace.where(id: AiConversation.active.select(:workspace_id)).find_each do |workspace|
        ::Ai::ConversationService.new(workspace: workspace, user: nil).cleanup_old_conversations
      end
    end
  end
end
