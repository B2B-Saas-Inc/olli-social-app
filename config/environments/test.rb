require "active_support/core_ext/integer/time"

Rails.application.configure do
  # OmniAuth requires rack.session; add a minimal session store for request specs
  config.middleware.use ActionDispatch::Session::CookieStore, key: "_olli_test_session"

  config.enable_reloading = false
  config.eager_load = ENV["CI"].present?

  config.public_file_server.headers = {
    "Cache-Control" => "public, max-age=#{1.hour.to_i}"
  }

  config.consider_all_requests_local = true
  config.action_controller.perform_caching = false
  config.cache_store = :null_store

  config.action_dispatch.show_exceptions = :rescuable

  config.action_controller.allow_forgery_protection = false

  config.active_storage.service = :test

  # Specs inspect and perform jobs in memory instead of writing to Solid Queue.
  config.active_job.queue_adapter = :test

  config.action_mailer.perform_caching = false
  config.action_mailer.delivery_method = :test
  config.action_mailer.default_url_options = { host: "www.example.com" }

  config.active_support.deprecation = :stderr
  config.active_support.disallowed_deprecation = :raise
  config.active_support.disallowed_deprecation_warnings = []
end
