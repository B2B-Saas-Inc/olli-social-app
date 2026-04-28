# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists content drafts with optional campaign/user filters.
    class GetDrafts < BaseTool
      def self.definition
        {
          name: "get_drafts",
          description: "List content drafts in the workspace.",
          parameters: {
            type: "object",
            properties: {
              campaign_id: { type: "integer", description: "Filter by campaign ID" },
              user_id: { type: "integer", description: "Filter by author user ID" },
              limit: { type: "integer", description: "Max results (default: 20)" }
            }
          }
        }
      end

      # Retrieve a paginated list of drafts.
      #
      # @param input [Hash] optional filters
      # @return [Hash] :drafts array and :total count
      def call(input)
        drafts = workspace.drafts
        drafts = drafts.where(campaign_id: input["campaign_id"]) if input["campaign_id"].present?
        drafts = drafts.where(user_id: input["user_id"]) if input["user_id"].present?
        drafts = drafts.limit(input["limit"] || 20).order(updated_at: :desc)

        {
          drafts: drafts.map { |d|
            { id: d.id, content: d.content&.truncate(200), platform: d.platform,
              user: d.user&.display_name || d.user&.email,
              campaign_id: d.campaign_id, scheduled_for: d.scheduled_for, updated_at: d.updated_at }
          },
          total: drafts.count
        }
      end
    end
  end
end
