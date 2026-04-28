# frozen_string_literal: true

module Api
  module V1
    class AnalyticsController < BaseController
      # Skip policy_scope - analytics index is not a standard resource listing
      skip_after_action :verify_policy_scoped, only: [:index, :posts]

      # GET /api/v1/workspaces/:workspace_id/analytics
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)
        trigger_linkedin_sync_if_stale
        analytics = {
          workspace: workspace_stats,
          campaigns: campaign_stats(start_date, end_date),
          content: content_stats(start_date, end_date),
          assets: asset_stats(start_date, end_date),
          amplification: amplification_stats(start_date, end_date),
          ai_usage: ai_usage_stats(start_date, end_date),
          linkedin: linkedin_stats(start_date, end_date),
          content_by_day: content_by_day(start_date, end_date),
          top_posts: top_published_posts(start_date, end_date)
        }
        render json: { data: analytics, meta: { period: period, start_date: start_date, end_date: end_date, generated_at: Time.current } }
      end

      # GET /api/v1/workspaces/:workspace_id/analytics/posts
      def posts
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)
        trigger_linkedin_sync_if_stale
        linkedin_posts = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)
          .includes(:user)
        render json: { data: build_post_analytics(linkedin_posts, start_date, end_date), meta: { period: period } }
      end

      private

      def workspace_stats
        { id: current_workspace.id, name: current_workspace.name,
          active_members: current_workspace.workspace_memberships.active_members.count,
          total_members: current_workspace.workspace_memberships.count }
      end

      def campaign_stats(s, e)
        c = current_workspace.campaigns
        { total: c.count, active: c.active_campaigns.count,
          completed: c.where(status: :completed).count,
          created_in_period: c.where(created_at: s..e).count }
      end

      def content_stats(s, e)
        events = current_workspace.calendar_events.where(created_at: s..e)
        { drafts_created: current_workspace.drafts.where(created_at: s..e).count,
          events_scheduled: events.count,
          events_published: events.where(status: :published).count,
          events_failed: events.where(status: :failed).count }
      end

      def asset_stats(s, e)
        assets = current_workspace.assets
        { total: assets.count, uploaded_in_period: assets.where(created_at: s..e).count,
          by_type: assets.group(:asset_type).count }
      end

      def amplification_stats(s, e)
        { posts: current_workspace.amplification_posts.where(created_at: s..e).count,
          total_participants: AmplificationParticipant.joins(:amplification_post)
            .where(amplification_posts: { workspace_id: current_workspace.id })
            .where(created_at: s..e).count }
      end

      def ai_usage_stats(s, e)
        logs = current_workspace.ai_usage_logs.where(created_at: s..e)
        { total_requests: logs.count,
          total_tokens: logs.sum("input_tokens + output_tokens"),
          total_cost_cents: logs.sum(:cost_cents) }
      end

      def linkedin_stats(s, e)
        posts = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: s..e)
        agg = posts.select(
          "COUNT(*) AS post_count",
          "COALESCE(SUM((linkedin_metrics->>'impressions')::int), 0) AS total_impressions",
          "COALESCE(SUM((linkedin_metrics->>'likes')::int), 0) AS total_likes",
          "COALESCE(SUM((linkedin_metrics->>'comments')::int), 0) AS total_comments",
          "COALESCE(SUM((linkedin_metrics->>'shares')::int), 0) AS total_shares",
          "COALESCE(SUM((linkedin_metrics->>'clicks')::int), 0) AS total_clicks"
        ).take
        te = agg.total_likes + agg.total_comments + agg.total_shares
        er = agg.total_impressions > 0 ? (te.to_f / agg.total_impressions * 100).round(2) : 0.0
        { total_posts: agg.post_count, total_impressions: agg.total_impressions,
          total_likes: agg.total_likes, total_comments: agg.total_comments,
          total_shares: agg.total_shares, total_clicks: agg.total_clicks,
          total_engagement: te, engagement_rate: er }
      end

      def content_by_day(s, e)
        current_workspace.calendar_events.where(scheduled_for: s..e)
          .group("DATE(scheduled_for)").order("DATE(scheduled_for)").count
          .map { |date, count| { date: date.to_s, count: count } }
      end

      def top_published_posts(s, e)
        current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: s..e)
          .includes(:user)
          .sort_by { |p| -(p.linkedin_metrics&.dig("impressions").to_i) }
          .first(5)
          .map do |post|
            m = post.linkedin_metrics || {}
            imp = m["impressions"].to_i; eng = m["likes"].to_i + m["comments"].to_i + m["shares"].to_i
            { id: post.id, title: post.title, content_preview: post.content&.truncate(120),
              impressions: imp, engagement: eng,
              engagement_rate: imp > 0 ? (eng.to_f / imp * 100).round(2) : 0.0 }
          end
      end

      def build_post_analytics(posts, s, e)
        posts.map do |post|
          m = post.linkedin_metrics || {}
          { id: post.id, content_preview: post.content&.truncate(120),
            impressions: m["impressions"].to_i, likes: m["likes"].to_i,
            comments: m["comments"].to_i, shares: m["shares"].to_i }
        end
      end

      def trigger_linkedin_sync_if_stale
        integration = current_workspace.integrations.find_by(platform: "linkedin", status: :active)
        return unless integration
        return if integration.last_sync_at.present? && integration.last_sync_at > 1.hour.ago
        LinkedinSyncJob.perform_later(current_workspace.id)
      end

      def resolve_period(period)
        case period
        when "current_month" then [Time.current.beginning_of_month, Time.current.end_of_month]
        when "last_month" then [1.month.ago.beginning_of_month, 1.month.ago.end_of_month]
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
