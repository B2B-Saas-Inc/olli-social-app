# frozen_string_literal: true

module Ai
  # The avatar's post-number tools. They read what GET analytics/posts reads and
  # sit behind the same analytics module flag; syncing X also needs the Team plan.
  class PostMetricsTools
    PERIODS = %w[last_7_days last_30_days last_90_days current_month last_month all_time].freeze
    NETWORKS = PostMetrics::Coverage::NETWORKS
    METRICS = CalendarEvent::METRICS_SQL
    REACH_SQL = "COALESCE((#{METRICS}->>'impressions')::int, (#{METRICS}->>'views')::int, 0)".freeze
    TOTALS_SQL = [
      "COUNT(*)",
      "COALESCE(SUM(#{REACH_SQL}), 0)",
      "COALESCE(SUM((#{METRICS}->>'likes')::int), 0)",
      "COALESCE(SUM((#{METRICS}->>'comments')::int), 0)",
      "COALESCE(SUM((#{METRICS}->>'shares')::int), 0)",
      "COALESCE(SUM((#{METRICS}->>'clicks')::int), 0)"
    ].map { |sql| Arel.sql(sql) }.freeze

    POST_METRICS_DESCRIPTION = "Read the numbers of published posts on every network Olli posts to (LinkedIn, X, " \
                               "Facebook, Instagram, Threads, Bluesky, YouTube) and of Reddit posts members added: totals per network, each post's " \
                               "impressions or views, likes, comments, shares and clicks, and coverage notes that " \
                               "say why a network reports no number (a missing permission, or X needing a manual " \
                               "sync). A post without numbers yet has synced_at null; do not read that as zero."

    SYNC_X_DESCRIPTION = "Ask Olli to read the latest X numbers now. X is never read automatically, because X " \
                         "bills every read: each X connection can be synced once a day, and X needs the Team plan. " \
                         "Numbers arrive a few minutes later; read them with get_post_metrics."

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # Totals over every network, for get_analytics.
    def self.totals(posts)
      count, reach, likes, comments, shares, clicks = posts.reorder(nil).pick(*TOTALS_SQL)
      { posts: count, impressions: reach, likes: likes, comments: comments, shares: shares, clicks: clicks }
    end

    def post_metrics(input)
      refusal = gate.module_refusal(:analytics)
      return refusal if refusal

      start_at, end_at = period(input[:period])
      posts = @workspace.calendar_events.where(platform: NETWORKS, status: :published, scheduled_for: start_at..end_at)
      posts = posts.where(platform: input[:platform]) if NETWORKS.include?(input[:platform])
      limit = (input[:limit] || 20).to_i.clamp(1, 100)

      {
        period: { name: input[:period].presence || "last_30_days", start: start_at.iso8601, end: end_at.iso8601 },
        networks: networks(posts),
        coverage: PostMetrics::Coverage.for(@workspace),
        posts: posts.includes(:social_account).order(scheduled_for: :desc).limit(limit).map { |post| post_entry(post) }
      }
    end

    def sync_x(_input = {})
      refusal = gate.module_refusal(:analytics)
      return refusal if refusal

      result = PostMetrics::ManualXSync.request(@workspace)
      case result.status
      when :queued then { success: true, status: "queued", next_sync_at: result.next_sync_at }
      when :too_soon then { success: false, error: "X numbers can be synced once a day.", next_sync_at: result.next_sync_at }
      when :not_on_plan then gate.plan_refusal(:x_publishing)
      else { success: false, error: "Connect an X account first." }
      end
    end

    private

    def gate
      FeatureGate.new(workspace: @workspace, user: @user)
    end

    def period(name)
      case name
      when "last_7_days" then [7.days.ago.beginning_of_day, Time.current]
      when "last_90_days" then [90.days.ago.beginning_of_day, Time.current]
      when "current_month" then [Time.current.beginning_of_month, Time.current.end_of_month]
      when "last_month" then [1.month.ago.beginning_of_month, 1.month.ago.end_of_month]
      when "all_time" then [Time.zone.local(2020, 1, 1), Time.current]
      else [30.days.ago.beginning_of_day, Time.current]
      end
    end

    def networks(posts)
      posts.reorder(nil).group(:platform).pluck(:platform, *TOTALS_SQL).map do |platform, count, reach, likes, comments, shares, clicks|
        { platform: platform, posts: count, impressions_or_views: reach, likes: likes, comments: comments,
          shares: shares, clicks: clicks, engagement: likes + comments + shares }
      end
    end

    def post_entry(post)
      metrics = post.performance_metrics
      {
        id: post.id,
        platform: post.platform,
        account: post.social_account&.name,
        content_preview: post.content&.truncate(160),
        published_at: post.scheduled_for&.iso8601,
        url: post.external_post_url,
        impressions: metrics["impressions"]&.to_i,
        views: metrics["views"]&.to_i,
        likes: metrics["likes"]&.to_i,
        comments: metrics["comments"]&.to_i,
        shares: metrics["shares"]&.to_i,
        clicks: metrics["clicks"]&.to_i,
        synced_at: metrics["synced_at"]
      }
    end
  end
end
