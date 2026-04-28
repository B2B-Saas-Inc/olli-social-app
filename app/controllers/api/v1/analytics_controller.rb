# frozen_string_literal: true

module Api
  module V1
    # AnalyticsController provides workspace-level analytics and post-level
    # performance data. All aggregation is performed in SQL to avoid loading
    # large record sets into Ruby memory (MEDIUM-9 audit finding).
    class AnalyticsController < BaseController
      # GET /api/v1/workspaces/:workspace_id/analytics
      def index
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)

        # Trigger an async background metrics sync if LinkedIn is connected and stale (>1 hour)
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

      # GET /api/v1/workspaces/:workspace_id/analytics/posts
      #
      # Enhanced post-level analytics with EMV and follower data.
      # Uses SQL aggregation instead of Ruby iteration for totals.
      def posts
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)

        # Trigger an async background metrics sync if LinkedIn is connected and stale
        trigger_linkedin_sync_if_stale

        linkedin_posts = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)
          .includes(:user)
        render json: { data: build_post_analytics(linkedin_posts, start_date, end_date), meta: { period: period } }

        linkedin_posts = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)
          .includes(:user)

        # Build extension snapshot lookup for fallback impressions
        ext_impressions = extension_impression_snapshots(start_date, end_date)

        # Compute totals with SQL aggregation instead of Ruby iteration.
        # SQL sums for the JSONB metrics columns.
        totals = linkedin_posts.pick(
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'impressions')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'likes')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'comments')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'shares')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'clicks')::int), 0)")
        ) || [0, 0, 0, 0, 0]

        total_impressions, total_likes, total_comments, total_shares, total_clicks = totals

        # Add extension snapshot impressions if API-sourced impressions are zero
        if total_impressions == 0 && ext_impressions.any?
          total_impressions = ext_impressions.values.sum
        end

        total_engagement = total_likes + total_comments + total_shares
        engagement_rate = total_impressions > 0 ?
          (total_engagement.to_f / total_impressions * 100).round(2) : 0.0

        # Earned Media Value: industry average ~$5.22 per 1000 impressions for LinkedIn
        emv_usd = (total_impressions / 1000.0 * 5.22).round(2)

        # Follower data
        follower_snapshot = latest_follower_snapshot
        follower_count = follower_snapshot&.dig("data", "count").to_i

        # Follower delta: compare with snapshot from 30 days ago
        older_snapshot = ExtensionAnalyticsSnapshot
          .where(workspace_id: current_workspace.id)
          .by_type("follower_growth")
          .where("collected_at <= ?", 30.days.ago)
          .recent
          .first
        older_count = older_snapshot&.dig("data", "count").to_i
        follower_delta = follower_count > 0 && older_count > 0 ? follower_count - older_count : nil

        # Also check FollowerSnapshot model for follower data
        if follower_count == 0
          latest_fs = FollowerSnapshot
            .where(workspace_id: current_workspace.id, platform: "linkedin")
            .order(snapshot_date: :desc)
            .first
          follower_count = latest_fs&.follower_count.to_i if latest_fs

          older_fs = FollowerSnapshot
            .where(workspace_id: current_workspace.id, platform: "linkedin")
            .where("snapshot_date <= ?", 30.days.ago)
            .order(snapshot_date: :desc)
            .first
          if latest_fs && older_fs
            follower_delta = latest_fs.follower_count.to_i - older_fs.follower_count.to_i
          end
        end

        render json: {
          data: {
            total_impressions: total_impressions,
            total_likes: total_likes,
            total_comments: total_comments,
            total_shares: total_shares,
            total_clicks: total_clicks,
            total_engagement: total_engagement,
            engagement_rate: engagement_rate,
            emv_usd: emv_usd,
            follower_count: follower_count,
            follower_delta: follower_delta,
            posts: post_entries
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

      def workspace_stats
        {
          id: current_workspace.id,
          name: current_workspace.name,
          active_members: current_workspace.workspace_memberships.active_members.count,
          total_members: current_workspace.workspace_memberships.count
        }
      end

      # Campaign counts for the period.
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

      # Asset upload metrics for the period.
      def asset_stats(start_date, end_date)
        assets = current_workspace.assets
        {
          total: assets.count,
          uploaded_in_period: assets.where(created_at: start_date..end_date).count,
          by_type: assets.group(:asset_type).count
        }
      end

      # Amplification participation metrics for the period.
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

      # AI usage metrics for the period, computed entirely in SQL.
      def ai_usage_stats(start_date, end_date)
        logs = current_workspace.ai_usage_logs.where(created_at: start_date..end_date)
        {
          total_requests: logs.count,
          total_tokens: logs.sum("input_tokens + output_tokens"),
          total_cost_cents: logs.sum(:cost_cents)
        }
      end

      # LinkedIn engagement metrics for the period.
      #
      # Uses SQL SUM aggregation instead of Ruby iteration (fixes MEDIUM-9).
      # Falls back to integration org-aggregate stats, then extension snapshots.
      def linkedin_stats(start_date, end_date)
        linkedin_scope = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)

        # Aggregate metrics in SQL instead of iterating in Ruby
        totals = linkedin_scope.pick(
          Arel.sql("COUNT(*)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'impressions')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'likes')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'comments')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'shares')::int), 0)"),
          Arel.sql("COALESCE(SUM((linkedin_metrics->>'clicks')::int), 0)")
        ) || [0, 0, 0, 0, 0, 0]

        total_posts, total_impressions, total_likes, total_comments, total_shares, total_clicks = totals

        # Fallback 1: if API-sourced impressions are still zero, try aggregate
        # org stats stored on the integration by the sync job
        if total_impressions == 0
          integration = current_workspace.integrations.find_by(platform: "linkedin", status: :active)
          org_aggregate = integration&.platform_settings&.dig("org_aggregate_impressions").to_i
          total_impressions = org_aggregate if org_aggregate > 0

          org_clicks = integration&.platform_settings&.dig("org_aggregate_clicks").to_i
          total_clicks = org_clicks if org_clicks > 0 && total_clicks == 0
        end

        # Fallback 2: pull from extension snapshots
        if total_impressions == 0
          extension_imps = extension_impression_snapshots(start_date, end_date)
          total_impressions = extension_imps.values.sum
        end

        # Surface follower count from extension snapshots if available
        follower_snapshot = latest_follower_snapshot
        follower_count = follower_snapshot&.dig("data", "count").to_i

        # Also check FollowerSnapshot model for follower data
        if follower_count == 0
          latest_fs = FollowerSnapshot
            .where(workspace_id: current_workspace.id, platform: "linkedin")
            .order(snapshot_date: :desc)
            .first
          follower_count = latest_fs&.follower_count.to_i if latest_fs
        end

        total_engagement = total_likes + total_comments + total_shares
        engagement_rate = total_impressions > 0 ?
          (total_engagement.to_f / total_impressions * 100).round(2) : 0.0

        {
          total_posts: linkedin_posts.count,
          total_impressions: total_impressions,
          total_likes: total_likes,
          total_comments: total_comments,
          total_shares: total_shares,
          total_clicks: total_clicks,
          total_engagement: total_engagement,
          engagement_rate: engagement_rate,
          follower_count: follower_count
        }
      end

      # Content volume by day using SQL grouping.
      def content_by_day(start_date, end_date)
        current_workspace.calendar_events
          .where(scheduled_for: start_date..end_date)
          .group("DATE(scheduled_for)")
          .order("DATE(scheduled_for)")
          .count
          .map { |date, count| { date: date.to_s, count: count } }
      end

      # Top 5 published posts by impressions.
      #
      # Previously loaded ALL posts into memory, sorted in Ruby, and took
      # the top 5 (audit finding MEDIUM-9). Now uses SQL ORDER BY + LIMIT
      # with a COALESCE expression on the JSONB impressions field.
      #
      # Extension snapshot fallback: if no posts have API impressions, we
      # fall back to a secondary lookup using cached snapshot data rather
      # than loading all posts.
      def top_published_posts(start_date, end_date)
        # Primary path: sort by API-sourced impressions in SQL
        top_posts = current_workspace.calendar_events
          .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)
          .includes(:user)
          .order(Arel.sql("COALESCE((linkedin_metrics->>'impressions')::int, 0) DESC"))
          .limit(5)

        # Check if the top result has any impressions; if not, try extension fallback
        ext_impressions = nil
        if top_posts.first && (top_posts.first.linkedin_metrics || {})["impressions"].to_i == 0
          ext_impressions = extension_impression_snapshots(start_date, end_date)

          if ext_impressions.any?
            # We need the extension data to sort. Load only posts that have
            # matching URNs in the snapshot data to avoid loading all posts.
            all_urns = ext_impressions.keys
            posts_with_ext = current_workspace.calendar_events
              .where(platform: "linkedin", status: :published, scheduled_for: start_date..end_date)
              .where(linkedin_post_id: all_urns)
              .includes(:user)
              .limit(50)

            # Sort the matched subset by extension impressions and take top 5
            top_posts = posts_with_ext
              .sort_by { |p| -(ext_impressions[p.linkedin_post_id].to_i) }
              .first(5)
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

      # Triggers an async LinkedIn sync if the integration data is stale.
      def trigger_linkedin_sync_if_stale
        integration = current_workspace.integrations.find_by(platform: "linkedin", status: :active)
        return unless integration
        return if integration.last_sync_at.present? && integration.last_sync_at > 1.hour.ago
        LinkedinSyncJob.perform_later(current_workspace.id)
      end

      # Returns a Hash mapping linkedin_post_urn => impression_count from extension snapshots
      def extension_impression_snapshots(start_date, end_date)
        @_ext_impressions ||= begin
          snapshots = ExtensionAnalyticsSnapshot
            .where(workspace_id: current_workspace.id)
            .by_type("post_impressions")
            .in_range(start_date, end_date)

          impressions_by_urn = {}
          snapshots.each do |snap|
            urn = snap.data["linkedin_post_urn"]
            count = snap.data["impression_count"].to_i
            next unless urn.present? && count > 0

            # Keep the highest impression count per URN (snapshots may have multiple readings)
            if impressions_by_urn[urn].nil? || count > impressions_by_urn[urn]
              impressions_by_urn[urn] = count
            end
          end
          impressions_by_urn
        end
      end

      # Returns the effective impression count for a post, preferring API metrics
      # and falling back to extension snapshots when API returns 0
      def effective_impressions(post, ext_impressions)
        api_impressions = (post.linkedin_metrics || {})["impressions"].to_i
        return api_impressions if api_impressions > 0

        # Try matching by linkedin_post_id (which may be the full URN or just the ID)
        post_id = post.linkedin_post_id
        return 0 unless post_id.present?

        # Direct URN match
        return ext_impressions[post_id] if ext_impressions[post_id]

        # If post_id is a bare ID, try matching against URNs containing it
        ext_impressions.each do |urn, count|
          return count if urn.end_with?(post_id) || post_id.end_with?(urn.split(":").last.to_s)
        end

        0
      end

      # Returns the latest follower_growth snapshot for this workspace
      def latest_follower_snapshot
        ExtensionAnalyticsSnapshot
          .where(workspace_id: current_workspace.id)
          .by_type("follower_growth")
          .recent
          .first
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
