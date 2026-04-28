# frozen_string_literal: true

module Api
  module V1
    class LeaderboardController < BaseController
      # Skip policy_scope - leaderboard index is a computed view, not a resource listing
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/leaderboard
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)
        members = load_members
        leaderboard = members.map { |m| build_leaderboard_entry(m, start_date, end_date) }
        leaderboard.sort_by! { |entry| -entry[:score] }
        leaderboard.each_with_index { |entry, i| entry[:rank] = i + 1 }
        render json: { data: leaderboard, meta: { period: period, start_date: start_date, end_date: end_date, total_members: leaderboard.size } }
      end

      private

      def load_members
        memberships = current_workspace.workspace_memberships.active_members.includes(:user)
        if params[:team_id].present?
          team = current_workspace.teams.find(params[:team_id])
          memberships = memberships.where(user_id: team.members.pluck(:id))
        end
        memberships
      end

      def build_leaderboard_entry(membership, start_date, end_date)
        user = membership.user
        dc = current_workspace.drafts.where(user: user, created_at: start_date..end_date).count
        pc = current_workspace.calendar_events.where(user: user, status: :published, created_at: start_date..end_date).count
        ac = AmplificationParticipant.joins(:amplification_post)
          .where(user: user, amplification_posts: { workspace_id: current_workspace.id })
          .where(created_at: start_date..end_date).count
        li = compute_linkedin_engagement(user, start_date, end_date)
        score = (dc * 1) + (pc * 3) + (ac * 2) + (li[:likes] * 1) + (li[:comments] * 2) + (li[:shares] * 3)
        { user: { id: user.id, display_name: user.display_name || user.full_name, photo_url: user.photo_url, email: user.email },
          role: membership.role, score: score, drafts_count: dc, published_count: pc, amplifications_count: ac,
          engagement_breakdown: { drafts: dc, published: pc, amplifications: ac,
            linkedin_likes: li[:likes], linkedin_comments: li[:comments], linkedin_shares: li[:shares] } }
      end

      def compute_linkedin_engagement(user, s, e)
        posts = current_workspace.calendar_events.where(user: user, platform: "linkedin", status: :published, created_at: s..e)
        likes = 0; comments = 0; shares = 0
        posts.each { |p| m = p.linkedin_metrics || {}; likes += m["likes"].to_i; comments += m["comments"].to_i; shares += m["shares"].to_i }
        { likes: likes, comments: comments, shares: shares }
      end

      def resolve_period(period)
        case period
        when "current_month" then [Time.current.beginning_of_month, Time.current.end_of_month]
        when "last_month" then [1.month.ago.beginning_of_month, 1.month.ago.end_of_month]
        when "current_week" then [Time.current.beginning_of_week, Time.current.end_of_week]
        when "last_7_days" then [7.days.ago.beginning_of_day, Time.current]
        when "last_30_days" then [30.days.ago.beginning_of_day, Time.current]
        when "last_90_days" then [90.days.ago.beginning_of_day, Time.current]
        when "all_time" then [Time.new(2020, 1, 1), Time.current]
        else [Time.current.beginning_of_month, Time.current.end_of_month]
        end
      end
    end
  end
end
