# frozen_string_literal: true
# Stripe global configuration
# Set once at boot — do NOT set Stripe.api_key anywhere else
Stripe.api_key = ENV.fetch('STRIPE_SECRET_KEY')
Stripe.api_version = '2024-12-18.acacia'
# Uncomment for verbose Stripe logging in development:
# Stripe.log_level = Stripe::LEVEL_INFO if Rails.env.development?
