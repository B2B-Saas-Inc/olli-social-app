# frozen_string_literal: true

module Ai
  module AvatarTools
    # Sends a reply in a LinkedIn messaging conversation.
    class ReplyToLinkedinConversation < BaseTool
      def self.definition
        {
          name: "reply_to_linkedin_conversation",
          description: "Send a reply in a LinkedIn messaging conversation. Requires an active LinkedIn integration.",
          parameters: { type: "object", properties: {
            conversation_id: { type: "string", description: "LinkedIn conversation ID" },
            message: { type: "string", description: "Reply message text" }
          }, required: ["conversation_id", "message"] }
        }
      end

      # Delegate to the LinkedIn messaging service.
      #
      # @param input [Hash] required: "conversation_id", "message"
      # @return [Hash] :success and :message
      def call(input)
        integration = workspace.integrations.where(platform: "linkedin", status: :active).first
        raise "No active LinkedIn integration found" unless integration

        Integrations::LinkedinMessagingService.new(
          workspace: workspace, integration: integration
        ).reply(conversation_id: input["conversation_id"], message: input["message"])

        { success: true, message: "Reply sent to LinkedIn conversation #{input['conversation_id']}" }
      end
    end
  end
end
