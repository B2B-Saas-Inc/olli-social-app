# frozen_string_literal: true

module Ai
  module AvatarTools
    # Updates an existing draft's content or metadata.
    class UpdateDraft < BaseTool
      def self.definition
        {
          name: "update_draft",
          description: "Update an existing content draft. Can change content, platform, campaign association, or scheduled time.",
          parameters: {
            type: "object",
            properties: {
              draft_id: { type: "string", description: "The UUID of the draft to update" },
              content: { type: "string", description: "New content for the draft" },
              platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Change target platform" },
              campaign_id: { type: "string", description: "Associate with a campaign UUID" },
              scheduled_for: { type: "string", format: "date-time", description: "Schedule for publishing (ISO 8601)" }
            },
            required: ["draft_id"]
          }
        }
      end

      # Apply partial updates to the draft.
      #
      # @param input [Hash] required: "draft_id"
      # @return [Hash] :success and :draft or :errors
      def call(input)
        draft = workspace.drafts.find(input["draft_id"])

        attrs = {}
        attrs[:content] = input["content"] if input.key?("content")
        attrs[:platform] = input["platform"] if input["platform"].present?
        attrs[:campaign_id] = input["campaign_id"] if input.key?("campaign_id")
        attrs[:scheduled_for] = input["scheduled_for"] if input.key?("scheduled_for")

        if draft.update(attrs)
          {
            success: true,
            draft: { id: draft.id, content: draft.content&.truncate(200), platform: draft.platform,
                     campaign_id: draft.campaign_id, scheduled_for: draft.scheduled_for, updated_at: draft.updated_at }
          }
        else
          { success: false, errors: draft.errors.full_messages }
        end
      end
    end
  end
end
