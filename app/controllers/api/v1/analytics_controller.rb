# frozen_string_literal: true

module Api
  module V1
    class AnalyticsController < BaseController
      # GET /api/v1/workspaces/:workspace_id/analytics
      def index
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)

        # Trigger a background metrics sync if LinkedIn is connected and stale (>1 hour)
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

        render json: {
          data: analytics,
          meta: {
            period: period,
            start_date: start_date,
            end_date: end_date,
            generated_at: Time.current
          }
        }
      end

      private

      def workspace_stats
        {
          id: current_workspace.id,
          name: current_workspace.name,
          active_members: current_workspace.workspace_memberships.active_members.count,
          total_members: current_workspace.workspace_memberships.count
        }
      end

      def campaign_stats(start_date, end_date)
        campaigns = current_workspace.campaigns
        {
          total: campaigns.count,
          active: campaigns.active_campaigns.count,
          completed: campaigns.where(status: :completed).count,
          created_in_period: campaigns.where(created_at: start_date..end_date).count
        }
      end

      def content_stats(start_date, end_date)
        events = current_workspace.calendar_events.where(created_at: start_date..end_date)
        {
          drafts_created: current_workspace.drafts.where(created_at: start_date..end_date).count,
          events_scheduled: events.count,
          events_published: events.where(status: :published).count,
          events_failed: events.where(status: :failed).count
        }
      end

      def asset_stats(start_date, end_date)
        assets = current_workspace.assets
        {
          total: assets.count,
          uploaded_in_period: assets.where(created_at: start_date..end_date).count,
          by_type: assets.group(:asset_type).count
        }
      end

      def amplification_stats(start_date, end_date)
        {
          posts: current_workspace.amplification_posts
                                  .where(created_at: start_date..end_date)
                                  .count,
          total_participants: AmplificationParticipant
                                .joins(:amplification_post)
                                .where(amplification_posts: { workspace_id: current_workspace.id })
                                .where(created_at: start_date..end_date)
                                .count
        }
      end

      def ai_usage_stats(start_date, end_date)
        logs = current_workspace.ai_usage_logs.where(created_at: start_date..end_date)
        {
          total_requests: logs.count,
          total_tokens: logs.sum("input_tokens + output_tokens"),
          total_cost_cents: logs.sum(:cost_cents)
        }
      end

      def linkedin_stats(_start_date, _end_date)
        integration = current_workspace.integrations.find_by(platform: "linkedin", status: :active)
        return empty_linkedin_stats unless integration

        org_id = integration.platform_settings&.dig("selected_organization_id")
        return empty_linkedin_stats unless org_id

        post_service = Linkedin::PostService.new(integration)
        analytics = post_service.fetch_analytics(organization_id: org_id)

        total_engagement = analytics[:total_likes].to_i + analytics[:total_comments].to_i + analytics[:total_shares].to_i
        total_impressions = analytics[:total_impressions].to_i
        engagement_rate = total_impressions > 0 ?
          (total_engagement.to_f / total_impressions * 100).round(2) : 0.0

        linkedin_posts = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published)

        {
          total_posts: linkedin_posts.count,
          total_impressions: total_impressions,
          total_likes: analytics[:total_likes].to_i,
          total_comments: analytics[:total_comments].to_i,
          total_shares: analytics[:total_shares].to_i,
          total_clicks: analytics[:total_clicks].to_i,
          total_engagement: total_engagement,
          engagement_rate: engagement_rate
        }
      rescue StandardError => e
        Rails.logger.error("[Analytics] LinkedIn stats failed: #{e.message}")
        empty_linkedin_stats
      end

      def empty_linkedin_stats
        { total_posts: 0, total_impressions: 0, total_likes: 0, total_comments: 0,
          total_shares: 0, total_clicks: 0, total_engagement: 0, engagement_rate: 0.0 }
      end

      def content_by_day(start_date, end_date)
        current_workspace.calendar_events
          .where(scheduled_for: start_date..end_date)
          .group("DATE(scheduled_for)")
          .order("DATE(scheduled_for)")
          .count
          .map { |date, count| { date: date.to_s, count: count } }
      end

      def top_published_posts(start_date, end_date)
        current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)
          .includes(:user)
          .sort_by { |p| -(p.linkedin_metrics&.dig("impressions").to_i) }
          .first(5)
          .map do |post|
            metrics = post.linkedin_metrics || {}
            impressions = metrics["impressions"].to_i
            likes = metrics["likes"].to_i
            comments = metrics["comments"].to_i
            shares = metrics["shares"].to_i
            engagement = likes + comments + shares

            {
              id: post.id,
              title: post.title,
              content_preview: post.content&.truncate(120),
              platform: post.platform,
              scheduled_for: post.scheduled_for,
              published_by: {
                id: post.user.id,
                display_name: post.user.display_name || post.user.full_name
              },
              impressions: impressions,
              likes: likes,
              comments: comments,
              shares: shares,
              engagement: engagement,
              engagement_rate: impressions > 0 ?
                (engagement.to_f / impressions * 100).round(2) : 0.0
            }
          end
      end

      def trigger_linkedin_sync_if_stale
        integration = current_workspace.integrations.find_by(platform: "linkedin", status: :active)
        return unless integration
        return if integration.last_sync_at.present? && integration.last_sync_at > 1.hour.ago

        # Run synchronously so the current request has fresh data
        LinkedinSyncJob.perform_now(current_workspace.id)
      end

      def resolve_period(period)
        case period
        when "current_month"
          [Time.current.beginning_of_month, Time.current.end_of_month]
        when "last_month"
          last_month = 1.month.ago
          [last_month.beginning_of_month, last_month.end_of_month]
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
