# frozen_string_literal: true

module Ai
  module AvatarTools
    # Updates an existing campaign's attributes.
    class UpdateCampaign < BaseTool
      def self.definition
        {
          name: "update_campaign",
          description: "Update an existing campaign. Can change title, description, purpose, status, or dates.",
          parameters: {
            type: "object",
            properties: {
              id: { type: "string", description: "Campaign ID (required)" },
              title: { type: "string", description: "New campaign title" },
              description: { type: "string", description: "New campaign description" },
              purpose: { type: "string", enum: %w[awareness conversion engagement nurture], description: "Campaign purpose" },
              status: { type: "string", enum: %w[draft active completed archived], description: "Campaign status" },
              start_date: { type: "string", format: "date", description: "Campaign start date (YYYY-MM-DD)" },
              end_date: { type: "string", format: "date", description: "Campaign end date (YYYY-MM-DD)" }
            },
            required: ["id"]
          }
        }
      end

      # Apply partial updates to the campaign identified by input["id"].
      #
      # @param input [Hash] required: "id"; optional attribute overrides
      # @return [Hash] :success boolean and :campaign or :errors
      def call(input)
        campaign = workspace.campaigns.find(input["id"])

        attrs = {}
        attrs[:title] = input["title"] if input["title"].present?
        attrs[:description] = input["description"] if input.key?("description")
        attrs[:purpose] = input["purpose"] if input["purpose"].present?
        attrs[:status] = input["status"] if input["status"].present?
        attrs[:start_date] = input["start_date"] if input.key?("start_date")
        attrs[:end_date] = input["end_date"] if input.key?("end_date")

        if campaign.update(attrs)
          { success: true, campaign: { id: campaign.id, title: campaign.title, status: campaign.status } }
        else
          { success: false, errors: campaign.errors.full_messages }
        end
      end
    end
  end
end
