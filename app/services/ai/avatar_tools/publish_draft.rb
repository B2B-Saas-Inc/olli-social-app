# frozen_string_literal: true

module Ai
  module AvatarTools
    # Publishes a draft to its target social platform.
    class PublishDraft < BaseTool
      def self.definition
        {
          name: "publish_draft",
          description: "Publish a draft immediately to the connected social platform (e.g., LinkedIn). " \
                       "The draft must exist and the workspace must have the target platform connected. " \
                       "Use get_drafts first to find the draft ID, and get_integrations to verify a " \
                       "connected account exists.",
          parameters: {
            type: "object",
            properties: {
              draft_id: { type: "string", description: "The UUID of the draft to publish" },
              integration_id: { type: "string", description: "Specific integration UUID to publish through. If omitted, uses the workspace's default active integration for the draft's platform." },
              author_type: { type: "string", enum: %w[member organization], description: "Publish as personal profile (member) or company page (organization). Default: member." }
            },
            required: ["draft_id"]
          }
        }
      end

      # Enqueue the draft for async publishing.
      #
      # @param input [Hash] required: "draft_id"
      # @return [Hash] :success, :draft, and :message
      def call(input)
        draft = workspace.drafts.find(input["draft_id"])

        integration = if input["integration_id"].present?
          workspace.integrations.find(input["integration_id"])
        else
          workspace.integrations.where(platform: draft.platform, status: :active).first
        end

        raise "No active #{draft.platform} integration found. Connect #{draft.platform} first." unless integration

        author_type = input["author_type"] || "member"
        draft.update!(integration_id: integration.id, status: :publishing)
        PublishLinkedinPostJob.perform_later(draft, author_type: author_type)

        {
          success: true,
          draft: { id: draft.id, content: draft.content&.truncate(100), platform: draft.platform,
                   status: "publishing", integration: integration.account_name },
          message: "Draft is being published to #{draft.platform}. It may take a moment to appear."
        }
      rescue ActiveRecord::RecordNotFound
        { error: "Draft not found with ID: #{input['draft_id']}" }
      end
    end
  end
end
