# frozen_string_literal: true

# PostHog: product events, feature flags, error tracking and logs.
#
# Server-side ingestion uses POSTHOG_INGEST_HOST. POSTHOG_HOST is not used here:
# it may point at an app host or a reverse proxy, and events sent there are lost.
#
# Without POSTHOG_API_KEY nothing is initialized and every capture is a no-op.
require Rails.root.join("lib/posthog_scrubber").to_s

posthog_key = ENV["POSTHOG_API_KEY"].presence

PostHog::Rails.configure do |config|
  config.auto_capture_exceptions = true
  config.report_rescued_exceptions = true
  config.auto_instrument_active_job = true
  config.capture_user_context = true

  config.logs_enabled = posthog_key.present? && Rails.env.production? && ENV.fetch("POSTHOG_LOGS_ENABLED", "true") != "false"
  config.logs_level = ENV.fetch("POSTHOG_LOGS_LEVEL", "info").to_sym
  config.logs_notifications = %i[action_controller active_job action_mailer]
  config.logs_before_send = ->(record) { PosthogScrubber.log_record(record) }
end

if posthog_key
  PostHog.init do |config|
    config.api_key = posthog_key
    config.host = ENV["POSTHOG_INGEST_HOST"].presence || "https://us.i.posthog.com"
    config.test_mode = true if Rails.env.test?
    config.before_send = ->(event) { PosthogScrubber.event(event) }
    config.on_error = proc { |status, message| warn("[PostHog] delivery error #{status}: #{message}") }
  end
end
