# frozen_string_literal: true

module Linkedin
  # Reads every employee's personal LinkedIn post analytics through that
  # employee's own connection, and keeps them in calendar_events.linkedin_metrics
  # ("impressions", "members_reached", "clicks"). LinkedinSyncJob reads likes,
  # comments and reposts, and company page numbers, through the primary
  # connection; LinkedIn gives post analytics to the post's author only.
  #
  # Each connection is read on its own: one employee's expired token or rate
  # limit does not stop the others. What went wrong is kept on the connection
  # (PROBLEM) for the analytics page to show.
  class MemberAnalyticsSync
    # Where a connection keeps what went wrong with its last read, in platform_settings.
    PROBLEM = "member_analytics_problem"
    # Where a connection keeps its profile-wide numbers for the last 30 days.
    PROFILE = "member_analytics"
    # Older posts rarely move, and every post read costs three requests.
    LOOKBACK = 90.days
    # A post read this recently is left alone.
    FRESH_FOR = 12.hours
    # Posts read per connection per run; the least recently read go first, so
    # a long backlog is worked through over several runs.
    MAX_POSTS = 25
    # Seconds between posts, to stay clear of LinkedIn's throttles.
    PAUSE = 0.2

    Result = Data.define(:synced, :failed)

    def initialize(workspace)
      @workspace = workspace
    end

    def call
      synced = failed = 0

      connections.each do |integration|
        stored, ok = sync_connection(integration)
        synced += stored
        failed += 1 unless ok
      rescue ::CircuitBreaker::CircuitOpenError
        # LinkedIn is down for everyone: the other connections would fail too.
        Rails.logger.warn("[LinkedinMemberAnalytics] workspace #{@workspace.id}: LinkedIn is not answering, stopping")
        failed += 1
        break
      end

      Result.new(synced:, failed:)
    end

    private

    def connections
      @workspace.integrations.where(platform: "linkedin", status: :active).order(:created_at)
    end

    # @return [Array(Integer, Boolean)] posts stored, and whether the read finished
    def sync_connection(integration)
      service = MemberAnalyticsService.new(integration)
      stored = 0
      authors = Set.new

      posts_for(integration).each do |event|
        sleep(PAUSE) if stored.positive?
        totals = service.post_totals(event.linkedin_post_id)
        store(event, totals)
        stored += 1 if totals.present?
        authors << event.user_id if totals.present?
      rescue Faraday::ResourceNotFound
        # Deleted on LinkedIn: marked read, so it does not hold up the queue.
        store(event, {})
      end
      store_profile(integration, service) if profile_due?(integration)
      credit_reach(authors)

      remember(integration, refused_message(service), failed: false)
      log(:info, integration, "stored analytics for #{stored} posts")
      [stored, true]
    rescue Faraday::TooManyRequestsError
      remember(integration, "LinkedIn's rate limit was reached after #{stored} posts. The rest are read in the next sync.",
               failed: false)
      log(:warn, integration, "rate limited after #{stored} posts")
      [stored, false]
    rescue ::CircuitBreaker::CircuitOpenError
      raise
    rescue StandardError => e
      remember(integration, failure_message(e), failed: true)
      report(integration, e)
      [stored, false]
    end

    # The connection's own personal posts: ones it published, and ones its
    # member wrote before posts were tied to a connection.
    def posts_for(integration)
      @workspace.calendar_events
                .where(platform: "linkedin", status: :published)
                .where.not(linkedin_post_id: [nil, ""])
                .where("calendar_events.author_type IS DISTINCT FROM 'organization'")
                .where("calendar_events.integration_id = :id OR (calendar_events.integration_id IS NULL AND calendar_events.user_id = :user_id)",
                       id: integration.id, user_id: integration.user_id)
                .where("COALESCE(calendar_events.published_at, calendar_events.scheduled_for) >= ?", LOOKBACK.ago)
                .where("calendar_events.linkedin_metrics->>'analytics_synced_at' IS NULL " \
                       "OR calendar_events.linkedin_metrics->>'analytics_synced_at' < ?", FRESH_FOR.ago.utc.iso8601)
                .order(Arel.sql("calendar_events.linkedin_metrics->>'analytics_synced_at' ASC NULLS FIRST"),
                       Arel.sql("COALESCE(calendar_events.published_at, calendar_events.scheduled_for) DESC"))
                .limit(MAX_POSTS)
    end

    # Merged in SQL: LinkedinSyncJob writes likes and comments to the same
    # column, and neither job may undo the other's write. With no numbers the
    # post is still marked read, so it does not hold up the queue.
    def store(event, totals)
      values = totals.to_h.transform_values(&:to_i)
      values["impressions_source"] = "member_analytics" if values.key?("impressions")
      values["analytics_synced_at"] = Time.current.utc.iso8601

      CalendarEvent.where(id: event.id).update_all(
        ["linkedin_metrics = COALESCE(linkedin_metrics, '{}'::jsonb) || ?::jsonb", values.to_json]
      )
    end

    # New impressions earn points (Points::Ledger#linkedin_reach).
    def credit_reach(authors)
      ledger = Points::Ledger.new
      User.where(id: authors.to_a).find_each { |user| ledger.linkedin_reach(@workspace, user) }
    end

    def profile_due?(integration)
      synced_at = integration.platform_settings.to_h.dig(PROFILE, "synced_at")
      synced_at.blank? || Time.zone.parse(synced_at) < FRESH_FOR.ago
    end

    def store_profile(integration, service)
      profile = service.profile_totals.merge("days" => 30, "synced_at" => Time.current.utc.iso8601)
      merge_settings(integration, PROFILE => profile)
    end

    # The analytics page shows why the last read failed or left numbers out.
    # A clean read clears it.
    def remember(integration, message, failed:)
      return if message.nil? && integration.platform_settings.to_h[PROBLEM].nil?

      if message
        merge_settings(integration, PROBLEM => { "message" => message, "failed" => failed, "at" => Time.current.utc.iso8601 })
      else
        Integration.where(id: integration.id).update_all(["platform_settings = platform_settings - ?::text", PROBLEM])
      end
    end

    # One key changes in SQL, so a setting saved meanwhile is not overwritten.
    def merge_settings(integration, values)
      Integration.where(id: integration.id).update_all(
        ["platform_settings = COALESCE(platform_settings, '{}'::jsonb) || ?::jsonb", values.to_json]
      )
    end

    def refused_message(service)
      return if service.refused.empty?

      service.refused.map { |key, message| "LinkedIn did not give #{key.tr("_", " ")}: #{message}" }.join(" ")
    end

    def failure_message(error)
      case error
      when Linkedin::ReconnectRequiredError
        "LinkedIn signed this connection out. Reconnect LinkedIn to read this profile's analytics."
      when Faraday::ForbiddenError
        "#{Social::ErrorMessage.from(error)} Reconnect LinkedIn to grant the post analytics permission."
      else
        Social::ErrorMessage.from(error)
      end
    end

    # LinkedIn refusing a request (expired token, missing permission) is
    # LinkedIn's answer, not a bug: it is logged and shown, not reported.
    def report(integration, error)
      log(:warn, integration, "failed: #{Social::ErrorMessage.from(error)}")
      return if error.is_a?(Faraday::ClientError) || error.is_a?(Social::PublishError)

      Rails.error.report(error, handled: true, context: {
                           user_id: integration.user_id,
                           feature: "linkedin_sync",
                           sync_stage: "member_analytics",
                           workspace_id: @workspace.id,
                           integration_id: integration.id
                         })
    end

    def log(level, integration, message)
      Rails.logger.public_send(level, "[LinkedinMemberAnalytics] integration #{integration.id}: #{message}")
    end
  end
end
