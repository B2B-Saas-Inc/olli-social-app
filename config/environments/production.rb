require "active_support/core_ext/integer/time"

Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true

  config.consider_all_requests_local = false

  config.action_controller.perform_caching = true

  config.active_storage.service = ENV["AWS_BUCKET"].present? ? :amazon : :local

  # TLS is terminated by Fly.io proxy (force_https in fly.toml).
  # Rails force_ssl causes redirect loops behind reverse proxies.
  config.assume_ssl = true
  config.force_ssl = false

  config.logger = ActiveSupport::TaggedLogging.logger(STDOUT)
  config.log_tags = [:request_id]
  # :debug logs SQL and request bodies, so production never goes below :info.
  requested_level = ENV.fetch("RAILS_LOG_LEVEL", "info")
  config.log_level = %w[info warn error fatal unknown].include?(requested_level) ? requested_level.to_sym : :info

  config.action_mailer.perform_caching = false
  # PostHog is the only outbound path. Without POSTHOG_SECRET_KEY a send raises.
  config.action_mailer.delivery_method = :posthog
  config.action_mailer.default_url_options = { host: "api.ollisocial.com", protocol: "https" }

  config.i18n.fallbacks = true

  config.active_support.deprecation = :notify
  config.active_support.disallowed_deprecation = :log
  config.active_support.report_deprecations = false

  config.active_record.dump_schema_after_migration = false

  config.cache_store = :solid_cache_store
end
