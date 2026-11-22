# OmniAuth configuration is handled via Devise initializer.
# This file contains additional OmniAuth middleware settings.
OmniAuth.config.allowed_request_methods = %i[post get]
OmniAuth.config.silence_get_warning = true

# Pin the host for OAuth callback URLs in production so they aren't
# derived from the internal request host behind Fly.io's proxy.
OmniAuth.config.full_host = ENV.fetch("API_BASE_URL", "https://api.ollisocial.com").sub(%r{/v1\z}, "") if Rails.env.production?

# Handle OmniAuth failures
OmniAuth.config.on_failure = proc do |env|
  OmniAuth::FailureEndpoint.new(env).redirect_to_failure
end
