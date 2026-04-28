# frozen_string_literal: true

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
# Production log level: :info by default. Never use :debug in production
  # as it logs full SQL queries, request bodies, and other sensitive data.
  # Override via RAILS_LOG_LEVEL env var if needed (e.g. "warn" for quieter logs).
  #
  # Enforce a floor of :info to prevent accidental :debug in production.
  requested_level = ENV.fetch("RAILS_LOG_LEVEL", "info").to_sym
  safe_levels = %i[info warn error fatal unknown]
  config.log_level = safe_levels.include?(requested_level) ? requested_level : :info

config.action_mailer.perform_caching = false
config.action_mailer.delivery_method = :resend
config.action_mailer.default_url_options = { host: "api.olli.social", protocol: "https" }

config.i18n.fallbacks = true

config.active_support.deprecation = :notify
config.active_support.disallowed_deprecation = :log
config.active_support.report_deprecations = false

config.active_record.dump_schema_after_migration = false

config.cache_store = :solid_cache_store
end

