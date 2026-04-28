# frozen_string_literal: true

module Ai
  module AvatarTools
    # Creates a new content draft.
    class CreateDraft < BaseTool
      def self.definition
        {
          name: "create_draft",
          description: "Create a new content draft.",
          parameters: {
            type: "object",
            properties: {
              content: { type: "string", description: "Draft body content (required)" },
              platform: { type: "string", enum: %w[linkedin twitter facebook instagram], description: "Target platform (default: linkedin)" },
              campaign_id: { type: "string", description: "Associate with a campaign" },
              scheduled_for: { type: "string", format: "date-time", description: "When to publish (ISO 8601)" }
            },
            required: ["content"]
          }
        }
      end

      # Persist a new draft for the current user.
      #
      # @param input [Hash] required: "content"
      # @return [Hash] :success and :draft or :errors
      def call(input)
        draft = workspace.drafts.new(
          content: input["content"], platform: input["platform"] || "linkedin",
          campaign_id: input["campaign_id"], scheduled_for: input["scheduled_for"], user: user
        )

        if draft.save
          { success: true, draft: { id: draft.id, platform: draft.platform } }
        else
          { success: false, errors: draft.errors.full_messages }
        end
      end
    end
  end
end
