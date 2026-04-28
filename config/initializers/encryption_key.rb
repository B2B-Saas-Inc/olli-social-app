# frozen_string_literal: true

# Security: Enforce that ENCRYPTION_KEY is set before the application boots.
#
# ENCRYPTION_KEY is used by attr_encrypted to encrypt sensitive fields such as
# OAuth access tokens and refresh tokens (see Integration and OAuthToken models).
# Without a valid key, all encrypted data would be stored with a null key
# (32 zero-bytes), effectively rendering encryption useless.
#
# This initializer raises a hard error if ENCRYPTION_KEY is missing or too short,
# preventing the application from starting in an insecure state.

Rails.application.config.after_initialize do
  encryption_key = ENV["ENCRYPTION_KEY"]

  if encryption_key.blank?
    raise <<~ERROR
      ============================================================
      FATAL: ENCRYPTION_KEY environment variable is not set.

      ENCRYPTION_KEY is required to encrypt OAuth tokens and other
      sensitive data at rest. The application cannot start without it.

      Generate a 32-byte hex key:
        ruby -e "require 'securerandom'; puts SecureRandom.hex(32)"

      Then set it in your environment:
        export ENCRYPTION_KEY="your-generated-key"
      ============================================================
    ERROR
  end

  if encryption_key.bytesize < 32
    raise <<~ERROR
      ============================================================
      FATAL: ENCRYPTION_KEY is too short (#{encryption_key.bytesize} bytes).

      ENCRYPTION_KEY must be at least 32 bytes to provide adequate
      security for AES-256-GCM encryption. Current length: #{encryption_key.bytesize} bytes.

      Generate a valid 32-byte hex key:
        ruby -e "require 'securerandom'; puts SecureRandom.hex(32)"
      ============================================================
    ERROR
  end
end
