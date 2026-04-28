# frozen_string_literal: true

module Ai
  module AvatarTools
    # Retrieves full details of a single draft by ID.
    class GetDraft < BaseTool
      def self.definition
        {
          name: "get_draft",
          description: "Get full details of a single draft including complete content. " \
                       "Use this when you need to read, review, or reference a specific draft's full text. " \
                       "Use get_drafts (list) first to find the draft ID.",
          parameters: {
            type: "object",
            properties: {
              draft_id: { type: "string", description: "The UUID of the draft to retrieve" }
            },
            required: ["draft_id"]
          }
        }
      end

      # Load a single draft with all fields.
      #
      # @param input [Hash] required: "draft_id"
      # @return [Hash] :draft with full attributes
      def call(input)
        draft = workspace.drafts.find(input["draft_id"])

        {
          draft: {
            id: draft.id, content: draft.content, platform: draft.platform,
            status: draft.status, user: draft.user&.display_name || draft.user&.email,
            campaign_id: draft.campaign_id, scheduled_for: draft.scheduled_for,
            created_at: draft.created_at, updated_at: draft.updated_at
          }
        }
      end
    end
  end
end
