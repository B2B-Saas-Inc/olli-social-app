# OmniAuth configuration is handled via Devise initializer.
# This file contains additional OmniAuth middleware settings.
OmniAuth.config.allowed_request_methods = [:post, :get]
OmniAuth.config.silence_get_warning = true

# Handle OmniAuth failures
OmniAuth.config.on_failure = Proc.new do |env|
  OmniAuth::FailureEndpoint.new(env).redirect_to_failure
end
