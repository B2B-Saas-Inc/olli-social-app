# frozen_string_literal: true

module Ai
  module AvatarTools
    # Lists connected social platform integrations.
    class GetIntegrations < BaseTool
      def self.definition
        {
          name: "get_integrations",
          description: "List connected social platform integrations and their status. " \
                       "Shows which platforms (LinkedIn, Twitter, Slack) are connected, active, " \
                       "and available for publishing. Check this before attempting to publish a draft.",
          parameters: { type: "object", properties: {
            platform: { type: "string", enum: %w[linkedin twitter slack], description: "Filter by specific platform" }
          } }
        }
      end

      def call(input)
        scope = workspace.integrations
        scope = scope.where(platform: input["platform"]) if input["platform"].present?
        {
          integrations: scope.map { |i|
            { id: i.id, platform: i.platform, status: i.status, account_name: i.account_name,
              connected_at: i.created_at, last_synced_at: i.last_synced_at }
          },
          total: scope.count
        }
      end
    end
  end
end
