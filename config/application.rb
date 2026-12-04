# frozen_string_literal: true

require_relative "boot"
require "rails/all"

Bundler.require(*Rails.groups)

require_relative "../lib/middleware/fly_client_ip"
require_relative "../lib/middleware/reject_null_bytes"

module Olli
  class Application < Rails::Application
    config.load_defaults 8.0
    config.autoload_lib(ignore: %w[assets middleware tasks])
    config.api_only = true

    # Behind Fly, only Fly-Client-IP holds the visitor's address. Set before
    # Rails::Rack::Logger so the "Started ..." line names the visitor too.
    config.middleware.insert_after ActionDispatch::RemoteIp, FlyClientIp

    # Session middleware required by OmniAuth (API-only mode strips it by default).
    # It does not sign anyone in: see User.serialize_from_session.
    config.middleware.use ActionDispatch::Cookies
    config.middleware.use ActionDispatch::Session::CookieStore, key: "_olli_session"

    # A null byte in a parameter is the caller's error, not a 500. Added after
    # the gems have added theirs, so that Rack::Attack counts the request first.
    initializer "olli.reject_null_bytes", after: :load_config_initializers do |app|
      app.middleware.use RejectNullBytes
    end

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
