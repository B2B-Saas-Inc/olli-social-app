# frozen_string_literal: true

module PostMetrics
  # Reads the numbers of a workspace's published posts from each network and
  # keeps them in calendar_events.post_metrics. LinkedIn has its own sync
  # (LinkedinSyncJob) and column.
  class Sync
    FETCHERS = {
      "bluesky" => Fetchers::Bluesky,
      "youtube" => Fetchers::Youtube,
      "facebook" => Fetchers::Facebook,
      "instagram" => Fetchers::Instagram,
      "threads" => Fetchers::Threads,
      "twitter" => Fetchers::Twitter
    }.freeze
    # Read on a schedule. X bills every read, so it waits for someone to ask.
    AUTOMATIC = %w[bluesky youtube facebook instagram threads].freeze
    # Older posts rarely move, and every one read costs a request.
    LOOKBACK = 90.days
    # A post read this recently is left alone.
    FRESH_FOR = 1.hour

    Result = Data.define(:synced, :skipped, :failed)
    # Where a connection keeps what went wrong with its last read, in platform_settings.
    PROBLEM = "post_metrics_problem"

    # integration_ids limits the run to those connections.
    def initialize(workspace, platforms:, integration_ids: nil, fresh_for: FRESH_FOR)
      @workspace = workspace
      @platforms = platforms & FETCHERS.keys
      @integration_ids = integration_ids
      @fresh_for = fresh_for
    end

    def call
      synced = skipped = failed = 0

      events_by_integration.each do |integration, events|
        fetcher = FETCHERS.fetch(integration.platform).new(integration)
        unless fetcher.available?
          skipped += events.size
          log(:info, integration, "skipped #{events.size} posts (#{fetcher.unavailable_reason})")
          next
        end

        stored = store(fetcher.fetch(events.first(fetcher.class::MAX_POSTS)))
        synced += stored
        integration.update_column(:last_sync_at, Time.current) unless integration.platform == "twitter"
        remember(integration, fetcher.warning, failed: false)
        log(:info, integration, "stored numbers for #{stored} of #{events.size} posts")
      rescue StandardError => e
        failed += events.size
        remember(integration, Social::ErrorMessage.from(e), failed: true)
        report(integration, e)
      end

      Result.new(synced:, skipped:, failed:)
    end

    private

    def events_by_integration
      scope = @workspace.calendar_events.status_published
                        .where(platform: @platforms)
                        .where.not(external_post_id: [nil, ""])
                        .where("COALESCE(calendar_events.published_at, calendar_events.scheduled_for) >= ?", LOOKBACK.ago)
                        .where("calendar_events.post_metrics->>'synced_at' IS NULL OR calendar_events.post_metrics->>'synced_at' < ?",
                               @fresh_for.ago.utc.iso8601)
                        .joins(social_account: :integration)
                        .merge(Integration.status_active)
                        .includes(social_account: :integration)
                        .order(Arel.sql("COALESCE(calendar_events.published_at, calendar_events.scheduled_for) DESC"))
      scope = scope.where(integrations: { id: @integration_ids }) if @integration_ids

      scope.group_by { |event| event.social_account.integration }
    end

    def store(found)
      synced_at = Time.current.utc.iso8601
      found.each do |event, values|
        numbers = values.compact.transform_values(&:to_i).slice(*KEYS)
        # Only the numbers change, so no validation, callback or broadcast runs.
        event.update_column(:post_metrics, numbers.merge("synced_at" => synced_at))
      end
      found.size
    end

    # The analytics page shows why the last read failed or left numbers out
    # (PostMetrics::Coverage), instead of only "Not yet". A clean read clears it.
    def remember(integration, message, failed:)
      return if message.nil? && integration.platform_settings.to_h[PROBLEM].nil?

      # One key changes in SQL, so a setting saved meanwhile is not overwritten.
      connection = Integration.where(id: integration.id)
      if message
        problem = { "message" => message, "failed" => failed, "at" => Time.current.utc.iso8601 }
        connection.update_all(["platform_settings = platform_settings || jsonb_build_object(?::text, ?::jsonb)", PROBLEM, problem.to_json])
      else
        connection.update_all(["platform_settings = platform_settings - ?::text", PROBLEM])
      end
    end

    # A network refusing a request (expired token, deleted post, missing
    # permission) is the network's answer, not a bug: it is logged, not reported.
    def report(integration, error)
      log(:warn, integration, "failed: #{Social::ErrorMessage.from(error)}")
      return if error.is_a?(Faraday::ClientError) || error.is_a?(Social::PublishError)

      Rails.error.report(error, handled: true, context: { feature: "post_metrics_sync", platform: integration.platform,
                                                          workspace_id: @workspace.id, integration_id: integration.id })
    end

    def log(level, integration, message)
      Rails.logger.public_send(level, "[PostMetrics] #{integration.platform} integration #{integration.id}: #{message}")
    end
  end
end
