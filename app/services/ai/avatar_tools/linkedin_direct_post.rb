# frozen_string_literal: true

module Ai
  module AvatarTools
    # Creates and immediately publishes a LinkedIn post in one step.
    class LinkedinDirectPost < BaseTool
      def self.definition
        {
          name: "linkedin_direct_post",
          description: "Create and immediately publish a post to LinkedIn in one step. " \
                       "This is a convenience tool that creates a draft and publishes it. " \
                       "Requires an active LinkedIn integration. Use get_integrations to verify first.",
          parameters: { type: "object", properties: {
            content: { type: "string", description: "Post content to publish (required)" },
            author_type: { type: "string", enum: %w[member organization], description: "Publish as personal profile (member) or company page (organization). Default: member." },
            campaign_id: { type: "string", description: "Associate with a campaign UUID" },
            integration_id: { type: "string", description: "Specific LinkedIn integration UUID (optional)" }
          }, required: ["content"] }
        }
      end

      # Create a draft and enqueue it for immediate publishing.
      #
      # @param input [Hash] required: "content"
      # @return [Hash] :success, :draft, :integration, :message
      def call(input)
        integration = if input["integration_id"].present?
          workspace.integrations.find(input["integration_id"])
        else
          workspace.integrations.where(platform: "linkedin", status: :active).first
        end

        raise "No active LinkedIn integration found. Connect LinkedIn first." unless integration

        draft = workspace.drafts.create!(
          content: input["content"], platform: "linkedin",
          campaign_id: input["campaign_id"], user: user,
          integration_id: integration.id, status: :publishing
        )

        author_type = input["author_type"] || "member"
        PublishLinkedinPostJob.perform_later(draft, author_type: author_type)

        {
          success: true,
          draft: { id: draft.id, platform: "linkedin", status: "publishing" },
          integration: integration.account_name,
          message: "Post is being published to LinkedIn as #{author_type}. It may take a moment to appear."
        }
      rescue ActiveRecord::RecordNotFound
        { error: "Integration not found" }
      end
    end
  end
end
