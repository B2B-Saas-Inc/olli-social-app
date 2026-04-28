# frozen_string_literal: true

# attr_encrypted configuration
# Algorithm (aes-256-gcm) and key are set per-model via attr_encrypted :field, key: ENV["ENCRYPTION_KEY"]
# See app/models/integration.rb and app/models/oauth_token.rb for usage.
