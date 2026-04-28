# frozen_string_literal: true

# Controller: LeaderboardController
# Provides a scored leaderboard of workspace members based on content
# creation, publishing, amplification, and LinkedIn engagement.
#
# Performance: Uses batch queries to compute all member scores in a
# single pass instead of issuing per-member queries for each metric.
# This eliminates the O(N * M) N+1 pattern where N = members and
# M = metric types.
module Api
  module V1
    class LeaderboardController < BaseController
      # Skip policy_scope - leaderboard index is a computed view, not a resource listing
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/leaderboard
      # Returns a ranked list of members with their activity scores.
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)
        members = load_members
        leaderboard = members.map { |m| build_leaderboard_entry(m, start_date, end_date) }

        # Load members with eager-loaded users
        members = load_members

        # Load members with eager-loaded users
        members = load_members
        user_ids = members.map(&:user_id)

        # Batch-load all metric counts in single queries instead of per-member loops.
        # Each returns a Hash of { user_id => count }.
        drafts_by_user = batch_drafts_count(user_ids, start_date, end_date)
        published_by_user = batch_published_count(user_ids, start_date, end_date)
        amplifications_by_user = batch_amplifications_count(user_ids, start_date, end_date)
        linkedin_metrics_by_user = batch_linkedin_metrics(user_ids, start_date, end_date)

        # Batch-load previous period metrics for trend computation
        duration = end_date - start_date
        prev_start = start_date - duration
        prev_end = start_date
        prev_drafts = batch_drafts_count(user_ids, prev_start, prev_end)
        prev_published = batch_published_count(user_ids, prev_start, prev_end)
        prev_amplifications = batch_amplifications_count(user_ids, prev_start, prev_end)
        prev_linkedin = batch_linkedin_metrics(user_ids, prev_start, prev_end)

        # Build leaderboard entries from pre-loaded data
        leaderboard = members.map do |membership|
          build_entry_from_batch(
            membership, drafts_by_user, published_by_user,
            amplifications_by_user, linkedin_metrics_by_user,
            prev_drafts, prev_published, prev_amplifications, prev_linkedin
          )
        end

        # Sort by total score descending and assign ranks
        leaderboard.sort_by! { |entry| -entry[:score] }
        leaderboard.each_with_index { |entry, i| entry[:rank] = i + 1 }
        render json: { data: leaderboard, meta: { period: period, start_date: start_date, end_date: end_date, total_members: leaderboard.size } }
      end

      private

      # Loads workspace members with eager-loaded user associations.
      # Optionally filters by team if team_id is provided.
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

      # Returns { user_id => draft_count } for the given period using a single GROUP BY query.
      def batch_drafts_count(user_ids, start_date, end_date)
        current_workspace.drafts
          .where(user_id: user_ids, created_at: start_date..end_date)
          .group(:user_id)
          .count
      end

      # Returns { user_id => published_count } for the given period using a single GROUP BY query.
      def batch_published_count(user_ids, start_date, end_date)
        current_workspace.calendar_events
          .where(user_id: user_ids, status: :published, created_at: start_date..end_date)
          .group(:user_id)
          .count
      end

      # Returns { user_id => amplification_count } for the given period using a single GROUP BY query.
      def batch_amplifications_count(user_ids, start_date, end_date)
        AmplificationParticipant
          .joins(:amplification_post)
          .where(user_id: user_ids, amplification_posts: { workspace_id: current_workspace.id })
          .where(created_at: start_date..end_date)
          .group(:user_id)
          .count
      end

      # Returns { user_id => { likes:, comments:, shares: } } for LinkedIn engagement metrics.
      # Uses SQL-level aggregation on the JSON column to avoid loading individual post records.
      def batch_linkedin_metrics(user_ids, start_date, end_date)
        rows = current_workspace.calendar_events
          .where(user_id: user_ids, platform: "linkedin", status: :published, created_at: start_date..end_date)
          .group(:user_id)
          .select(
            "user_id",
            "COALESCE(SUM((linkedin_metrics->>'likes')::int), 0) AS total_likes",
            "COALESCE(SUM((linkedin_metrics->>'comments')::int), 0) AS total_comments",
            "COALESCE(SUM((linkedin_metrics->>'shares')::int), 0) AS total_shares"
          )

        result = {}
        rows.each do |row|
          result[row.user_id] = {
            likes: row.total_likes,
            comments: row.total_comments,
            shares: row.total_shares
          }
        end
        result
      end

      # Builds a leaderboard entry for a single member using pre-loaded batch data.
      # No additional database queries are issued.
      def build_entry_from_batch(membership, drafts, published, amplifications, linkedin, prev_drafts, prev_published, prev_amplifications, prev_linkedin)
        user = membership.user
        uid = user.id

        drafts_count = drafts[uid] || 0
        published_count = published[uid] || 0
        amplifications_count = amplifications[uid] || 0
        li = linkedin[uid] || { likes: 0, comments: 0, shares: 0 }

      # Returns { user_id => draft_count } for the given period using a single GROUP BY query.
      def batch_drafts_count(user_ids, start_date, end_date)
        current_workspace.drafts
          .where(user_id: user_ids, created_at: start_date..end_date)
          .group(:user_id)
          .count
      end

      # Returns { user_id => published_count } for the given period using a single GROUP BY query.
      def batch_published_count(user_ids, start_date, end_date)
        current_workspace.calendar_events
          .where(user_id: user_ids, status: :published, created_at: start_date..end_date)
          .group(:user_id)
          .count
      end

      # Returns { user_id => amplification_count } for the given period using a single GROUP BY query.
      def batch_amplifications_count(user_ids, start_date, end_date)
        AmplificationParticipant
          .joins(:amplification_post)
          .where(user_id: user_ids, amplification_posts: { workspace_id: current_workspace.id })
          .where(created_at: start_date..end_date)
          .group(:user_id)
          .count
      end

      # Returns { user_id => { likes:, comments:, shares: } } for LinkedIn engagement metrics.
      # Uses SQL-level aggregation on the JSON column to avoid loading individual post records.
      def batch_linkedin_metrics(user_ids, start_date, end_date)
        rows = current_workspace.calendar_events
          .where(user_id: user_ids, platform: "linkedin", status: :published, created_at: start_date..end_date)
          .group(:user_id)
          .select(
            "user_id",
            "COALESCE(SUM((linkedin_metrics->>'likes')::int), 0) AS total_likes",
            "COALESCE(SUM((linkedin_metrics->>'comments')::int), 0) AS total_comments",
            "COALESCE(SUM((linkedin_metrics->>'shares')::int), 0) AS total_shares"
          )

        result = {}
        rows.each do |row|
          result[row.user_id] = {
            likes: row.total_likes,
            comments: row.total_comments,
            shares: row.total_shares
          }
        end
        result
      end

      # Builds a leaderboard entry for a single member using pre-loaded batch data.
      # No additional database queries are issued.
      def build_entry_from_batch(membership, drafts, published, amplifications, linkedin, prev_drafts, prev_published, prev_amplifications, prev_linkedin)
        user = membership.user
        uid = user.id

        drafts_count = drafts[uid] || 0
        published_count = published[uid] || 0
        amplifications_count = amplifications[uid] || 0
        li = linkedin[uid] || { likes: 0, comments: 0, shares: 0 }

        # Score: drafts x1, published x3, amplifications x2, likes x1, comments x2, shares x3
        base_score = (drafts_count * 1) + (published_count * 3) + (amplifications_count * 2)
        linkedin_score = (li[:likes] * 1) + (li[:comments] * 2) + (li[:shares] * 3)
        total_score = base_score + linkedin_score

        # Compute trend from previous period batch data
        trend = compute_batch_trend(uid, drafts_count, published_count, amplifications_count, li,
                                    prev_drafts, prev_published, prev_amplifications, prev_linkedin)

        {
          user: {
            id: user.id,
            display_name: user.display_name || user.full_name,
            photo_url: user.photo_url,
            email: user.email
          },
          role: membership.role,
          score: total_score,
          trend: trend,
          drafts_count: drafts_count,
          published_count: published_count,
          amplifications_count: amplifications_count,
          engagement_breakdown: {
            drafts: drafts_count,
            published: published_count,
            amplifications: amplifications_count,
            linkedin_likes: li[:likes],
            linkedin_comments: li[:comments],
            linkedin_shares: li[:shares]
          }
        }
      end

      # Computes trend direction by comparing current vs previous period scores using batch data.
      def compute_batch_trend(uid, drafts, published, amps, li, prev_drafts, prev_published, prev_amps, prev_li)
        current_score = (drafts * 1) + (published * 3) + (amps * 2) +
                        (li[:likes] * 1) + (li[:comments] * 2) + (li[:shares] * 3)

        prev_li_data = prev_li[uid] || { likes: 0, comments: 0, shares: 0 }
        previous_score = ((prev_drafts[uid] || 0) * 1) + ((prev_published[uid] || 0) * 3) +
                         ((prev_amps[uid] || 0) * 2) + (prev_li_data[:likes] * 1) +
                         (prev_li_data[:comments] * 2) + (prev_li_data[:shares] * 3)

        if current_score > previous_score
          "up"
        elsif current_score < previous_score
          "down"
        else
          "same"
        end
      end

      # Resolves a human-readable period name to a start/end date range.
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
