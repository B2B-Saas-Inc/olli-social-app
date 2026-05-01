# frozen_string_literal: true

module Ai
  class ConversationService
    DEFAULT_PER_PAGE = 20

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # List conversations for the current user in the workspace
    def list_conversations(page: 1, per_page: DEFAULT_PER_PAGE)
      conversations = @workspace.ai_conversations
                                .where(user: @user)
                                .active
                                .recent
                                .limit(per_page)
                                .offset((page - 1) * per_page)

      conversations.map { |c| conversation_summary(c) }
    end

    # Get a single conversation with all messages
    def get_conversation(id:)
      conversation = @workspace.ai_conversations
                               .where(user: @user)
                               .active
                               .find(id)

      {
        id: conversation.id,
        title: conversation.title,
        status: conversation.status,
        metadata: conversation.metadata,
        created_at: conversation.created_at,
        updated_at: conversation.updated_at,
        messages: conversation.ai_messages.chronological.map do |m|
          {
            id: m.id,
            role: m.role,
            content: m.content,
            tool_name: m.tool_name,
            tool_input: m.tool_input,
            tool_result: m.tool_result,
            input_tokens: m.input_tokens,
            output_tokens: m.output_tokens,
            created_at: m.created_at
          }
        end
      }
    end

    # Soft delete a conversation
    def delete_conversation(id:)
      conversation = @workspace.ai_conversations
                               .where(user: @user)
                               .find(id)

      conversation.soft_delete!
      true
    end

    # Cleanup old conversations based on workspace plan retention policy
    def cleanup_old_conversations
      retention_days = plan_retention_days
      return if retention_days.nil? # nil means indefinite retention

      cutoff_date = retention_days.days.ago
      old_conversations = @workspace.ai_conversations
                                    .where("updated_at < ?", cutoff_date)
                                    .where.not(status: "deleted")

      count = old_conversations.count
      old_conversations.update_all(status: "deleted")

      Rails.logger.info("[ConversationService] Cleaned up #{count} old conversations for workspace #{@workspace.id}")
      count
    end

    private

    def conversation_summary(conversation)
      last_msg = conversation.last_message

      {
        id: conversation.id,
        title: conversation.title,
        status: conversation.status,
        message_count: conversation.message_count,
        created_at: conversation.created_at,
        updated_at: conversation.updated_at,
        last_message: if last_msg
                        {
                          role: last_msg.role,
                          content: last_msg.content&.truncate(100),
                          created_at: last_msg.created_at
                        }
                      end
      }
    end

    def plan_retention_days
      @workspace.workspace_subscription&.subscription_plan&.slug || "free"
      service = PlanFeatureService.new(@workspace)
      service.features[:conversation_retention_days]
    end
  end
end
