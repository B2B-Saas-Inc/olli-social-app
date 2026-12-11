# frozen_string_literal: true

module Api
  module V1
    class LeaderboardController < BaseController
      require_module :leaderboard

      # Skip policy_scope - leaderboard index is a computed view, not a resource listing
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/leaderboard
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)

        # Optionally filter by team
        members = leaderboard_service.memberships(team_id: params[:team_id])

        leaderboard = members.map do |membership|
          build_leaderboard_entry(membership, start_date, end_date)
        end

        leaderboard.sort_by! { |entry| -entry[:score] }
        leaderboard.each_with_index { |entry, i| entry[:rank] = i + 1 }

        render json: {
          data: leaderboard,
          meta: {
            period: period,
            start_date: start_date,
            end_date: end_date,
            team_id: params[:team_id],
            total_members: leaderboard.size
          }
        }
      end

      private

      def leaderboard_service
        @leaderboard_service ||= LeaderboardService.new(current_workspace)
      end

      def build_leaderboard_entry(membership, start_date, end_date)
        user = membership.user
        score = leaderboard_service.score(user, start_date, end_date)

        {
          user: {
            id: user.id,
            display_name: user.display_name || user.full_name,
            photo_url: user.photo_url,
            email: user.email
          },
          role: membership.role,
          score: score[:total],
          trend: compute_trend(user, score[:total], start_date, end_date),
          drafts_count: score[:drafts],
          published_count: score[:published],
          amplifications_count: score[:amplifications],
          engagement_breakdown: {
            drafts: score[:drafts],
            published: score[:published],
            amplifications: score[:amplifications],
            verified_amplifications: score[:verified_amplifications],
            self_reported_amplifications: score[:self_reported_amplifications],
            linkedin_likes: score[:likes],
            linkedin_comments: score[:comments],
            linkedin_shares: score[:shares],
            linkedin_impressions: score[:impressions],
            linkedin_members_reached: score[:members_reached],
            impressions_per_point: LeaderboardService::IMPRESSIONS_PER_POINT,
            points: score[:points]
          }
        }
      end

      # Compares with the period of the same length just before this one.
      def compute_trend(user, current_score, current_start, current_end)
        previous_start = current_start - (current_end - current_start)
        previous_score = leaderboard_service.score(user, previous_start, current_start)[:total]

        if current_score > previous_score
          "up"
        elsif current_score < previous_score
          "down"
        else
          "same"
        end
      end

      def resolve_period(period)
        case period
        when "current_month"
          [Time.current.beginning_of_month, Time.current.end_of_month]
        when "last_month"
          last_month = 1.month.ago
          [last_month.beginning_of_month, last_month.end_of_month]
        when "current_week"
          [Time.current.beginning_of_week, Time.current.end_of_week]
        when "last_7_days"
          [7.days.ago.beginning_of_day, Time.current]
        when "last_30_days"
          [30.days.ago.beginning_of_day, Time.current]
        when "last_90_days"
          [90.days.ago.beginning_of_day, Time.current]
        when "all_time"
          [Time.new(2020, 1, 1), Time.current]
        else
          [Time.current.beginning_of_month, Time.current.end_of_month]
        end
      end
    end
  end
end
