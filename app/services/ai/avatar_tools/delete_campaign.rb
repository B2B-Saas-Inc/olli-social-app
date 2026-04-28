# frozen_string_literal: true

module Ai
  module AvatarTools
    # Soft-deletes (archives) a campaign.
    class DeleteCampaign < BaseTool
      def self.definition
        {
          name: "delete_campaign",
          description: "Archive (soft-delete) a campaign by ID.",
          parameters: {
            type: "object",
            properties: {
              id: { type: "string", description: "Campaign ID to archive (required)" }
            },
            required: ["id"]
          }
        }
      end

      # Archive the campaign rather than destroying it.
      #
      # @param input [Hash] required: "id"
      # @return [Hash] :success and confirmation :message
      def call(input)
        campaign = workspace.campaigns.find(input["id"])
        campaign.update!(status: :archived)
        { success: true, message: "Campaign '#{campaign.title}' archived." }
      end
    end
  end
end
