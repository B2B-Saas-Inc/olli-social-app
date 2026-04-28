# frozen_string_literal: true

module Ai
  module AvatarTools
    # Retrieves the gamification leaderboard.
    class GetLeaderboard < BaseTool
      def self.definition
        {
          name: "get_leaderboard",
          description: "Get the gamification leaderboard showing team member rankings by content " \
                       "performance (posts published, engagement earned, amplification participation).",
          parameters: { type: "object", properties: {
            period: { type: "string", enum: %w[week month quarter all_time], description: "Time period for rankings (default: month)" },
            team_id: { type: "string", description: "Filter to a specific team UUID" },
            limit: { type: "integer", description: "Max results (default: 10)" }
          } }
        }
      end

      def call(input)
        period = input["period"] || "month"
        scope = workspace.leaderboard_entries.for_period(period)
        scope = scope.where(team_id: input["team_id"]) if input["team_id"].present?
        scope = scope.order(total_points: :desc).limit(input["limit"] || 10)
        {
          leaderboard: scope.map.with_index(1) { |entry, rank|
            { rank: rank, user_name: entry.user&.display_name || entry.user&.email,
              total_points: entry.total_points, posts_published: entry.posts_published,
              total_engagement: entry.total_engagement, amplification_actions: entry.amplification_actions }
          },
          period: period, total_participants: scope.count
        }
      end
    end
  end
end
