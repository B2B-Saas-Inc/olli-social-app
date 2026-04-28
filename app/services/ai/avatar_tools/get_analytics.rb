# frozen_string_literal: true

module Ai
  module AvatarTools
    # Returns a workspace analytics summary for a date range.
    class GetAnalytics < BaseTool
      def self.definition
        {
          name: "get_analytics",
          description: "Get workspace analytics summary including post performance, engagement metrics, and activity counts.",
          parameters: {
            type: "object",
            properties: {
              start_date: { type: "string", format: "date", description: "Start of analytics period (default: 30 days ago)" },
              end_date: { type: "string", format: "date", description: "End of analytics period (default: today)" }
            }
          }
        }
      end

      # Compute aggregate analytics using SQL where possible.
      #
      # @param input [Hash] optional: "start_date", "end_date"
      # @return [Hash] engagement metrics and activity counts
      def call(input)
        period_start = (input["start_date"] || 30.days.ago).to_datetime
        period_end = (input["end_date"] || Time.current).to_datetime

        posts = workspace.calendar_events.where(status: :published).where(scheduled_for: period_start..period_end)

        total_likes = posts.sum("COALESCE((linkedin_metrics->>'likes')::int, 0)")
        total_comments = posts.sum("COALESCE((linkedin_metrics->>'comments')::int, 0)")
        total_shares = posts.sum("COALESCE((linkedin_metrics->>'shares')::int, 0)")

        {
          period: { start: period_start.iso8601, end: period_end.iso8601 },
          total_posts: posts.count, total_likes: total_likes,
          total_comments: total_comments, total_shares: total_shares,
          total_engagement: total_likes + total_comments + total_shares,
          active_campaigns: workspace.campaigns.where(status: :active).count,
          team_members: workspace.workspace_memberships.where(status: :active).count,
          drafts_count: workspace.drafts.count,
          upcoming_events: workspace.calendar_events.upcoming.count
        }
      end
    end
  end
end
