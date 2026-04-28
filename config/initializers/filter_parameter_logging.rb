# frozen_string_literal: true

# Configure Rails to filter sensitive parameter values from log output.
#
# When a request includes parameters matching these patterns, Rails
# replaces the values with "[FILTERED]" in log entries. This prevents
# accidental exposure of secrets, credentials, and PII in log files,
# log aggregation services, and error tracking tools.
#
# This list is intentionally broad -- it is better to over-filter
# (and debug with Rails console) than to leak sensitive data in logs.
#
# Addresses LOW-8 from the adversarial audit.
Rails.application.config.filter_parameters += [
  # Authentication credentials
  :passw,           # password, password_confirmation, current_password
  :secret,          # secret_key, client_secret
  :token,           # access_token, refresh_token, reset_password_token
  :_key,            # api_key, secret_key, encryption_key
  :authorization,   # Authorization header value

  # Encryption and security
  :crypt,           # encrypted_*, encryption_key
  :salt,
  :certificate,
  :otp,             # one-time passwords
  :ssn,             # social security numbers

  # OAuth and API tokens
  :access_token,
  :refresh_token,
  :encrypted,
  :api_key,

  # Third-party service credentials
  :stripe,          # Stripe keys, webhook secrets
  :webhook_secret,
  :signing_secret,  # Slack signing secret

  # PII that should not appear in logs
  :credit_card,
  :card_number,
  :cvv,
  :cvc
]
