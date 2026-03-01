# frozen_string_literal: true

# NOTE: Add PostHog LM trace middleware to config/application.rb
# Inside the Application class, add:
#
#   config.middleware.use PosthogLmTrace
#
# Full snippet for reference:

require_relative "boot"
require "rails/all"

Bundler.require(*Rails.groups)

module Olli
  class Application < Rails::Application
    config.load_defaults 8.0
    config.autoload_lib(ignore: %w[assets tasks])
    config.api_only = true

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
