# frozen_string_literal: true

module Api
  module V1
    # AnalyticsController provides workspace-level analytics and post-level
    # performance data. All aggregation is performed in SQL to avoid loading
    # large record sets into Ruby memory (MEDIUM-9 audit finding).
    class AnalyticsController < BaseController
      # index stays open: the dashboard reads its summary.
      require_module :analytics, only: %i[posts employees sync_x]

      # Skip policy_scope - analytics index is not a standard resource listing
      skip_after_action :verify_policy_scoped, only: %i[index posts employees sync_x]

      # Networks whose published posts carry numbers. Slack is not one.
      SOCIAL_PLATFORMS = PostMetrics::Coverage::NETWORKS
      METRICS = CalendarEvent::METRICS_SQL
      # X reports impressions; YouTube, Facebook, Instagram and Threads report
      # views instead. Either one is the post's reach. Bluesky has neither.
      REACH_SQL = "COALESCE((#{METRICS}->>'impressions')::int, (#{METRICS}->>'views')::int, 0)".freeze
      # Per-network totals of each count. Written out so no key is interpolated.
      SUM_SQL = [
        "COALESCE(SUM((#{METRICS}->>'likes')::int), 0)",
        "COALESCE(SUM((#{METRICS}->>'comments')::int), 0)",
        "COALESCE(SUM((#{METRICS}->>'shares')::int), 0)",
        "COALESCE(SUM((#{METRICS}->>'clicks')::int), 0)"
      ].map { |sql| Arel.sql(sql) }.freeze

      # The counts a post or network can be missing. LinkedIn is left out: it
      # has its own sync and column.
      COUNTS = %w[impressions views likes comments shares].freeze
      # How many posts have each count, in COUNTS order. Written out like SUM_SQL.
      READ_SQL = [
        "COUNT(#{METRICS}->>'impressions')",
        "COUNT(#{METRICS}->>'views')",
        "COUNT(#{METRICS}->>'likes')",
        "COUNT(#{METRICS}->>'comments')",
        "COUNT(#{METRICS}->>'shares')"
      ].map { |sql| Arel.sql(sql) }.freeze

      # GET /api/v1/workspaces/:workspace_id/analytics
      #
      # Returns a comprehensive analytics summary for the workspace across
      # campaigns, content, assets, amplification, AI usage, and LinkedIn.
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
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
          networks: network_stats(published_posts(start_date, end_date)),
          content_by_day: content_by_day(start_date, end_date),
          top_posts: top_published_posts(start_date, end_date),
          previous_period: previous_activity(period, start_date, end_date)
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

      # GET /api/v1/workspaces/:workspace_id/analytics/employees
      #
      # Each member's reach on their personal LinkedIn posts in the period, read
      # through their own LinkedIn connection (Linkedin::MemberAnalyticsSync).
      def employees
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)

        render json: {
          data: Linkedin::EmployeeReach.new(current_workspace).rows(start_date, end_date),
          meta: { period: period, start_date: start_date, end_date: end_date }
        }
      end

      # GET /api/v1/workspaces/:workspace_id/analytics/posts
      #
      # Post-level numbers for every network Olli publishes to, with EMV and
      # follower data. Pass platform to see one network. Totals are summed in SQL.
      def posts
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        period = params[:period] || "current_month"
        start_date, end_date = resolve_period(period)

        # Trigger an async background metrics sync if LinkedIn is connected and stale
        trigger_linkedin_sync_if_stale

        posts = posts_on_platform(start_date, end_date)

        # Build extension snapshot lookup for fallback impressions
        ext_impressions = extension_impression_snapshots(start_date, end_date)

        networks, totals = network_totals(posts, ext_impressions)

        # Earned Media Value: industry average ~$5.22 per 1000 impressions for LinkedIn
        emv_usd = (totals[:total_impressions] / 1000.0 * 5.22).round(2)

        # Follower data
        follower_count, follower_delta = fetch_follower_data

        # Build per-post entries (limited to avoid memory bloat on huge result sets)
        listed = posts.includes(*::PostPreviews::Summary::INCLUDES).order(scheduled_for: :desc).limit(200).to_a
        summaries = ::PostPreviews::Summary.for(listed)
        post_entries = listed.map { |post| build_post_entry(post, ext_impressions).merge(summaries.fetch(post.id)) }

        render json: {
          data: {
            **totals,
            emv_usd: emv_usd,
            follower_count: follower_count,
            follower_delta: follower_delta,
            networks: networks,
            coverage: PostMetrics::Coverage.for(current_workspace),
            posts: post_entries,
            previous_period: previous_post_totals(period, start_date, end_date)
          },
          meta: {
            period: period,
            start_date: start_date,
            end_date: end_date,
            generated_at: Time.current
          }
        }
      end

      # POST /api/v1/workspaces/:workspace_id/analytics/sync_x
      #
      # X bills every read, so X numbers are read only when a member asks, and
      # each X connection at most once a day.
      def sync_x
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        result = PostMetrics::ManualXSync.request(current_workspace)

        case result.status
        when :queued
          render json: { data: { status: "queued", next_sync_at: result.next_sync_at } }, status: :accepted
        when :too_soon
          render json: {
            error: { code: "TOO_SOON", message: "X numbers can be synced once a day.",
                     details: { next_sync_at: result.next_sync_at } }
          }, status: :too_many_requests
        when :not_on_plan
          render json: { error: { code: "plan_limit", message: Social::XAccess::MESSAGE } }, status: :payment_required
        else
          render_error("Connect an X account first.", code: "not_connected")
        end
      end

      private

      # Published posts on every social network in the period.
      def published_posts(start_date, end_date)
        current_workspace.calendar_events.where(platform: SOCIAL_PLATFORMS, status: :published,
                                                scheduled_for: start_date..end_date)
      end

      # Published posts in the period, narrowed to one network when one is asked for.
      def posts_on_platform(start_date, end_date)
        posts = published_posts(start_date, end_date)
        SOCIAL_PLATFORMS.include?(params[:platform]) ? posts.where(platform: params[:platform]) : posts
      end

      # Per-network stats and their totals. LinkedIn's API rarely reports
      # impressions for personal posts; the Chrome extension's readings stand in
      # when it reported none.
      def network_totals(posts, ext_impressions)
        networks = network_stats(posts)
        linkedin = networks.find { |network| network[:platform] == "linkedin" }
        linkedin[:impressions] = ext_impressions.values.sum if linkedin && linkedin[:impressions].zero? && ext_impressions.any?

        impressions, likes, comments, shares, clicks =
          %i[impressions likes comments shares clicks].map { |key| networks.sum { |network| network[key] } }
        engagement = likes + comments + shares
        rate = impressions.positive? ? (engagement.to_f / impressions * 100).round(2) : 0.0

        [networks, { total_impressions: impressions, total_likes: likes, total_comments: comments,
                     total_shares: shares, total_clicks: clicks, total_engagement: engagement,
                     engagement_rate: rate }]
      end

      # The post totals for the window before this one, by the same rules.
      def previous_post_totals(period, start_date, end_date)
        previous_start, previous_end = previous_window(period, start_date, end_date)
        return unless previous_start

        posts = posts_on_platform(previous_start, previous_end)
        _, totals = network_totals(posts, extension_impression_snapshots(previous_start, previous_end))
        { start_date: previous_start, end_date: previous_end, **totals }
      end

      # What members did in the window before this one, by the same rules as
      # the period's own figures. Campaign and member counts are left out: they
      # are counts of now, and no history says what they were then.
      def previous_activity(period, start_date, end_date)
        previous_start, previous_end = previous_window(period, start_date, end_date)
        return unless previous_start

        { start_date: previous_start, end_date: previous_end,
          content: content_stats(previous_start, previous_end),
          ai_usage: ai_usage_stats(previous_start, previous_end) }
      end

      # Totals per network, in SQL. reach is impressions or views (REACH_SQL).
      def network_stats(posts)
        rows = posts.reorder(nil).group(:platform).pluck(
          :platform, Arel.sql("COUNT(*)"),
          Arel.sql("COUNT(*) FILTER (WHERE #{METRICS}->>'synced_at' IS NOT NULL)"),
          Arel.sql("COALESCE(SUM(#{REACH_SQL}), 0)"),
          *SUM_SQL, # likes, comments, shares, clicks
          Arel.sql("MAX(#{METRICS}->>'synced_at')"),
          *READ_SQL
        )

        rows = rows.sort_by { |row| SOCIAL_PLATFORMS.index(row.first) || SOCIAL_PLATFORMS.size }
        rows.map do |row|
          platform, total, with_numbers, reach, likes, comments, shares, clicks, synced_at, *read = row
          unread = platform == "linkedin" || with_numbers.zero? ? [] : COUNTS.zip(read).filter_map { |key, count| key if count.zero? }
          { platform: platform, posts: total, posts_with_numbers: with_numbers, impressions: reach,
            likes: likes, comments: comments, shares: shares, clicks: clicks,
            engagement: likes + comments + shares, synced_at: synced_at, unread: unread }
        end
      end

      # Workspace-level summary stats.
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

      # Content creation metrics for the period.
      # What members did in Olli: posts imported from a network are left out.
      def content_stats(start_date, end_date)
        events = current_workspace.calendar_events.made_in_olli.where(created_at: start_date..end_date)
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
          integration = current_workspace.integrations.primary_linkedin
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

        # Surface follower count
        follower_count, _delta = fetch_follower_data

        total_engagement = total_likes + total_comments + total_shares
        engagement_rate = if total_impressions > 0
                            (total_engagement.to_f / total_impressions * 100).round(2)
                          else
                            0.0
                          end

        {
          total_posts: total_posts,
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
        top_posts = published_posts(start_date, end_date)
                    .includes(:user)
                    .order(Arel.sql("#{REACH_SQL} DESC"), scheduled_for: :desc)
                    .limit(5)

        # Check if the top result has any impressions; if not, try extension fallback
        ext_impressions = nil
        if top_posts.first && reach(top_posts.first, nil) == 0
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
                        .sort_by { |p| -ext_impressions[p.linkedin_post_id].to_i }
                        .first(5)
          end
        end

        top_posts.map do |post|
          build_top_post_entry(post, ext_impressions)
        end
      end

      # Impressions, else views, as REACH_SQL; LinkedIn falls back to the extension.
      def reach(post, ext_impressions)
        return effective_impressions(post, ext_impressions) if post.platform == "linkedin"

        metrics = post.performance_metrics
        (metrics["impressions"] || metrics["views"]).to_i
      end

      # Build a hash entry for a single post in the posts endpoint.
      def build_post_entry(post, ext_impressions)
        metrics = post.performance_metrics
        impressions = reach(post, ext_impressions)
        likes = metrics["likes"].to_i
        comments = metrics["comments"].to_i
        shares = metrics["shares"].to_i
        clicks = metrics["clicks"].to_i

        {
          id: post.id,
          content_preview: Mentions::Renderer.display(post.content).truncate(120),
          platform: post.platform,
          published_at: post.scheduled_for&.iso8601,
          impressions: impressions,
          likes: likes,
          comments: comments,
          shares: shares,
          clicks: clicks,
          views: metrics["views"]&.to_i,
          url: post.external_post_url,
          imported: post.imported?,
          synced_at: metrics["synced_at"],
          # Counts the network did not give for this post: unknown, not 0.
          unread: post.platform == "linkedin" || metrics["synced_at"].blank? ? [] : COUNTS.select { |key| metrics[key].nil? },
          # What only Reddit's Post Insights reports.
          insights: (metrics.slice("upvote_ratio", "reposts", "awards", "top_countries") if post.platform == "reddit"),
          engagement_rate: if impressions > 0
                             ((likes + comments + shares).to_f / impressions * 100).round(2)
                           else
                             0.0
                           end,
          author: if post.user
                    {
                      id: post.user.id,
                      display_name: post.user.display_name || post.user.full_name,
                      photo_url: post.user.try(:photo_url)
                    }
                  end
        }
      end

      # Build a hash entry for a top post in the index endpoint.
      def build_top_post_entry(post, ext_impressions)
        metrics = post.performance_metrics
        impressions = reach(post, ext_impressions)
        likes = metrics["likes"].to_i
        comments = metrics["comments"].to_i
        shares = metrics["shares"].to_i
        engagement = likes + comments + shares

        {
          id: post.id,
          title: post.title,
          content_preview: Mentions::Renderer.display(post.content).truncate(120),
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
          engagement_rate: if impressions > 0
                             (engagement.to_f / impressions * 100).round(2)
                           else
                             0.0
                           end
        }
      end

      # Follower count and its change over 30 days, from the Chrome extension's
      # readings, else from LinkedIn's API. Either figure is nil when unknown, so
      # that unknown is never taken for zero. The two sources are never compared.
      #
      # @return [Array(Integer|nil, Integer|nil)] [follower_count, follower_delta]
      def fetch_follower_data
        extension_follower_data || api_follower_data || [nil, nil]
      end

      # Each member's extension reads that member's own LinkedIn account, so the
      # change compares one member's readings only.
      #
      # @return [Array, nil] nil when no extension has sent a follower count
      def extension_follower_data
        # follower_growth also carries connection counts, which are not followers,
        # and its data is free-form: only a whole number is a count.
        readings = ExtensionAnalyticsSnapshot
                   .where(workspace_id: current_workspace.id)
                   .by_type("follower_growth")
                   .where("data->>'count' ~ '^[0-9]+$'")
                   .recent
        latest = readings.first
        return unless latest

        older = readings.where(user_id: latest.user_id, collected_at: ..30.days.ago).first
        follower_figures(latest, older) { |reading| reading.data["count"].to_i }
      end

      # Counts read from LinkedIn's API, for the primary connection only: another
      # connection is another account.
      #
      # @return [Array, nil] nil when that connection has no reading
      def api_follower_data
        integration = current_workspace.integrations.primary_linkedin
        return unless integration

        readings = integration.follower_snapshots.by_platform("linkedin").recent
        latest = readings.first
        return unless latest

        older = readings.where(snapshot_date: ..30.days.ago.to_date).first
        follower_figures(latest, older, &:follower_count)
      end

      # The change is unknown without a reading from 30 days ago, and when the
      # latest reading is itself that old: it would be compared with itself.
      def follower_figures(latest, older)
        count = yield(latest)
        change = count - yield(older) if older && older != latest

        [count, change]
      end

      # Trigger an async LinkedIn metrics sync if the integration is stale.
      def trigger_linkedin_sync_if_stale
        integration = current_workspace.integrations.primary_linkedin
        return unless integration
        return if integration.last_sync_at.present? && integration.last_sync_at > 1.hour.ago

        # Run asynchronously so the analytics response is not blocked
        LinkedinSyncJob.perform_later(current_workspace.id)
      end

      # Returns a Hash mapping linkedin_post_urn => impression_count from extension snapshots.
      # Memoized per request and window to avoid repeated queries.
      def extension_impression_snapshots(start_date, end_date)
        @_ext_impressions ||= {}
        @_ext_impressions[[start_date, end_date]] ||= begin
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
            impressions_by_urn[urn] = count if impressions_by_urn[urn].nil? || count > impressions_by_urn[urn]
          end
          impressions_by_urn
        end
      end

      # Returns the effective impression count for a post, preferring API metrics
      # and falling back to extension snapshots when API returns 0.
      def effective_impressions(post, ext_impressions)
        api_impressions = (post.linkedin_metrics || {})["impressions"].to_i
        return api_impressions if api_impressions > 0
        return 0 if ext_impressions.blank?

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

      # Resolve a human-readable period name into a start/end date pair.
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

      # The window of the same length that ends just before this one starts. A
      # window still running (this month) counts only the part already gone, so
      # twelve days of December are set against the twelve days before them.
      # All time has nothing before it.
      def previous_window(period, start_date, end_date)
        return if period == "all_time"

        length = [end_date, Time.current].min - start_date
        # The periods' ranges include both ends, so this one stops a microsecond,
        # Postgres's finest step, before the current one begins.
        [start_date - length, start_date - Rational(1, 1_000_000)]
      end
    end
  end
end
