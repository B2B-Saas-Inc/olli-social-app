# frozen_string_literal: true

module Api
  module V1
    class LinkedinAnalyticsController < BaseController
      # GET /api/v1/workspaces/:workspace_id/linkedin_analytics
      def show
        integration = current_workspace.integrations
          .find_by(platform: "linkedin", status: :active)

        unless integration
          return render json: {
            data: nil,
            meta: { connected: false, message: "LinkedIn not connected" }
          }
        end

        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)

        linkedin_posts = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published)
          .where(created_at: start_date..end_date)
          .includes(:user)
          .order(created_at: :desc)

        summary = compute_summary(linkedin_posts)
        top_posts = compute_top_posts(linkedin_posts, limit: 10)
        daily_trend = compute_daily_trend(linkedin_posts)
        by_user = compute_by_user(linkedin_posts)

        render json: {
          data: {
            connected: true,
            summary: summary,
            top_posts: top_posts,
            daily_trend: daily_trend,
            by_user: by_user
          },
          meta: {
            period: period,
            start_date: start_date,
            end_date: end_date,
            generated_at: Time.current
          }
        }
      end

      private

      def compute_summary(posts)
        total_impressions = 0
        total_likes = 0
        total_comments = 0
        total_shares = 0
        total_clicks = 0

        posts.each do |p|
          metrics = p.linkedin_metrics || {}
          total_impressions += metrics["impressions"].to_i
          total_likes += metrics["likes"].to_i
          total_comments += metrics["comments"].to_i
          total_shares += metrics["shares"].to_i
          total_clicks += metrics["clicks"].to_i
        end

        total_engagement = total_likes + total_comments + total_shares
        engagement_rate = total_impressions > 0 ?
          (total_engagement.to_f / total_impressions * 100).round(2) : 0.0

        {
          total_posts: posts.size,
          total_impressions: total_impressions,
          total_likes: total_likes,
          total_comments: total_comments,
          total_shares: total_shares,
          total_clicks: total_clicks,
          total_engagement: total_engagement,
          engagement_rate: engagement_rate
        }
      end

      def compute_top_posts(posts, limit: 10)
        posts
          .sort_by { |p| -(p.linkedin_metrics&.dig("impressions").to_i) }
          .first(limit)
          .map do |post|
            metrics = post.linkedin_metrics || {}
            impressions = metrics["impressions"].to_i
            likes = metrics["likes"].to_i
            comments = metrics["comments"].to_i
            shares = metrics["shares"].to_i
            engagement = likes + comments + shares
            er = impressions > 0 ? (engagement.to_f / impressions * 100).round(2) : 0.0

            {
              id: post.id,
              title: post.title,
              content_preview: post.content&.truncate(120),
              scheduled_for: post.scheduled_for,
              impressions: impressions,
              likes: likes,
              comments: comments,
              shares: shares,
              clicks: metrics["clicks"].to_i,
              engagement_rate: er
            }
          end
      end

      def compute_daily_trend(posts)
        posts
          .group_by { |p| (p.scheduled_for || p.created_at).to_date.to_s }
          .map do |date, day_posts|
            impressions = day_posts.sum { |p| p.linkedin_metrics&.dig("impressions").to_i }
            engagement = day_posts.sum do |p|
              m = p.linkedin_metrics || {}
              m["likes"].to_i + m["comments"].to_i + m["shares"].to_i
            end
            {
              date: date,
              impressions: impressions,
              engagement: engagement,
              posts_count: day_posts.count
            }
          end
          .sort_by { |d| d[:date] }
      end

      def compute_by_user(posts)
        posts
          .group_by(&:user_id)
          .map do |user_id, user_posts|
            user = user_posts.first.user
            total_impressions = user_posts.sum { |p| p.linkedin_metrics&.dig("impressions").to_i }
            total_engagement = user_posts.sum do |p|
              m = p.linkedin_metrics || {}
              m["likes"].to_i + m["comments"].to_i + m["shares"].to_i
            end

            {
              user_id: user_id,
              display_name: user.display_name || user.full_name || user.email,
              photo_url: user.photo_url,
              posts_count: user_posts.count,
              total_impressions: total_impressions,
              total_engagement: total_engagement
            }
          end
          .sort_by { |u| -u[:total_engagement] }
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
        when "current_week"
          [Time.current.beginning_of_week, Time.current.end_of_week]
        when "all_time"
          [Time.new(2020, 1, 1), Time.current]
        else
          [Time.current.beginning_of_month, Time.current.end_of_month]
        end
      end
    end
  end
end
