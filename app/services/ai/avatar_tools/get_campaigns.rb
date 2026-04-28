# frozen_string_literal: true

module Ai
  module AvatarTools
    # Retrieves campaigns for the current workspace with optional filters.
    class GetCampaigns < BaseTool
      # JSON schema exposed to the AI function-calling interface.
      def self.definition
        {
          name: "get_campaigns",
          description: "List campaigns in the workspace. Can filter by status, team, or limit results.",
          parameters: {
            type: "object",
            properties: {
              status: { type: "string", enum: %w[draft active completed archived], description: "Filter by campaign status" },
              team_id: { type: "integer", description: "Filter by team ID" },
              limit: { type: "integer", description: "Max number of campaigns to return (default: 20)" }
            }
          }
        }
      end

      # Fetch campaigns with optional status/team filters.
      #
      # @param input [Hash] optional keys: "status", "team_id", "limit"
      # @return [Hash] :campaigns array and :total count
      def call(input)
        campaigns = workspace.campaigns.includes(:creator, :teams, :icps, :industries)
        campaigns = campaigns.by_status(input["status"]) if input["status"].present?
        campaigns = campaigns.for_team(input["team_id"]) if input["team_id"].present?
        campaigns = campaigns.limit(input["limit"] || 20)

        {
          campaigns: campaigns.map { |c|
            {
              id: c.id, title: c.title, description: c.description,
              status: c.status, purpose: c.purpose,
              start_date: c.start_date, end_date: c.end_date,
              teams: c.teams.pluck(:name),
              created_by: c.creator&.display_name || c.creator&.email,
              icps: c.icps.pluck(:name),
              industries: c.industries.pluck(:name),
              assigned_users_count: c.assigned_users.count,
              drafts_count: c.drafts.count,
              events_count: c.calendar_events.count
            }
          },
          total: campaigns.count
        }
      end
    end
  end
end
