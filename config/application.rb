# frozen_string_literal: true

require_relative "boot"
require "rails/all"

Bundler.require(*Rails.groups)

module Olli
  class Application < Rails::Application
    config.load_defaults 8.0
    config.autoload_lib(ignore: %w[assets tasks])
    config.api_only = true

    # Log sanitization -- insert early in the middleware stack so
    # sensitive header values are redacted before any logger sees them.
    config.middleware.insert_before Rails::Rack::Logger, "LogSanitizer"

    # Session middleware required by OmniAuth (API-only mode strips it by default)
    config.middleware.use ActionDispatch::Cookies
    config.middleware.use ActionDispatch::Session::CookieStore, key: "_olli_session"

    # Active Job queue adapter
    config.active_job.queue_adapter = :solid_queue

    # Time zone
    config.time_zone = "UTC"

    # Generators
    config.generators do |g|
      g.orm :active_record, primary_key_type: :uuid
    end
  end
end
