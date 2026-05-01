# frozen_string_literal: true

# Stripe global configuration.
# Set once at boot — do NOT set Stripe.api_key anywhere else.
#
# In production the secret key is required; missing it surfaces fast at boot.
# In other environments (test, CI, local dev without billing) the initializer
# is a no-op so the Rails app can boot without billing credentials configured.
# Code paths that actually call Stripe will fail with a clear Stripe::AuthenticationError
# instead of crashing the entire application at load time.
if ENV["STRIPE_SECRET_KEY"].present?
  Stripe.api_key = ENV.fetch("STRIPE_SECRET_KEY")
  Stripe.api_version = "2024-12-18.acacia"
elsif Rails.env.production?
  raise KeyError, "STRIPE_SECRET_KEY is required in production"
else
  Rails.logger.info("[Stripe] STRIPE_SECRET_KEY not set; Stripe API calls will fail until configured.")
end

# Uncomment for verbose Stripe logging in development:
# Stripe.log_level = Stripe::LEVEL_INFO if Rails.env.development?
