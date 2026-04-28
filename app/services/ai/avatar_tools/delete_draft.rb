# frozen_string_literal: true

module Ai
  module AvatarTools
    # Permanently deletes a content draft.
    class DeleteDraft < BaseTool
      def self.definition
        {
          name: "delete_draft",
          description: "Delete a content draft permanently. Use get_drafts first to find the draft ID.",
          parameters: {
            type: "object",
            properties: {
              draft_id: { type: "string", description: "The UUID of the draft to delete" }
            },
            required: ["draft_id"]
          }
        }
      end

      # Destroy the draft and return a confirmation.
      #
      # @param input [Hash] required: "draft_id"
      # @return [Hash] :success and :message
      def call(input)
        draft = workspace.drafts.find(input["draft_id"])
        title = draft.content&.truncate(50)
        draft.destroy!
        { success: true, message: "Draft deleted: '#{title}'" }
      end
    end
  end
end
