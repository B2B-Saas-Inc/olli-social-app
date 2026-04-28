# frozen_string_literal: true

module Ai
  module AvatarTools
    # Creates a new campaign in the workspace.
    class CreateCampaign < BaseTool
      def self.definition
        {
          name: "create_campaign",
          description: "Create a new campaign in the workspace.",
          parameters: {
            type: "object",
            properties: {
              title: { type: "string", description: "Campaign title (required)" },
              description: { type: "string", description: "Campaign description" },
              purpose: { type: "string", enum: %w[awareness conversion engagement other], description: "Campaign purpose" },
              status: { type: "string", enum: %w[draft active], description: "Initial status (default: draft)" },
              start_date: { type: "string", format: "date", description: "Campaign start date (YYYY-MM-DD)" },
              end_date: { type: "string", format: "date", description: "Campaign end date (YYYY-MM-DD)" },
              team_id: { type: "integer", description: "Assign to team by ID" }
            },
            required: ["title"]
          }
        }
      end

      # Create a campaign and optionally assign it to a team.
      #
      # @param input [Hash] required: "title"; optional: "description", "purpose", etc.
      # @return [Hash] :success boolean and :campaign or :errors
      def call(input)
        campaign = workspace.campaigns.new(
          title: input["title"],
          description: input["description"],
          purpose: input["purpose"] || "awareness",
          status: input["status"] || "draft",
          start_date: input["start_date"],
          end_date: input["end_date"],
          created_by_id: user.id
        )

        if campaign.save
          CampaignTeam.create(campaign: campaign, team_id: input["team_id"]) if input["team_id"].present?
          { success: true, campaign: { id: campaign.id, title: campaign.title, status: campaign.status } }
        else
          { success: false, errors: campaign.errors.full_messages }
        end
      end
    end
  end
end
