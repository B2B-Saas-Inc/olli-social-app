# frozen_string_literal: true

# OmniAuth configuration is handled via Devise initializer.
# This file contains additional OmniAuth middleware settings.
OmniAuth.config.allowed_request_methods = [:post, :get]
OmniAuth.config.silence_get_warning = true

# Pin the host for OAuth callback URLs in production so they aren't
# derived from the internal request host behind Fly.io's proxy.
if Rails.env.production?
  OmniAuth.config.full_host = ENV.fetch("API_BASE_URL", "https://api.olli.social").sub(%r{/v1\z}, "")
end

# Handle OmniAuth failures
OmniAuth.config.on_failure = Proc.new do |env|
  OmniAuth::FailureEndpoint.new(env).redirect_to_failure
end
