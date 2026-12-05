# frozen_string_literal: true

# PostHog Support identity verification. A hash of a user's distinct ID, signed
# with the project's identity verification secret, tells PostHog to find that
# user's tickets by who they are instead of by the browser that sent them, so
# they follow the user to other browsers and devices.
# https://posthog.com/docs/support/widget#identity-verification
#
# The hash does not expire. Whoever holds it can read and answer that user's
# tickets until the secret is rotated, so it goes to that user and nobody else.
class PosthogSupportIdentity
  class << self
    # The web app identifies a user to PostHog by their ID. Returns nil when no
    # secret is configured: support then stays tied to the browser.
    def for(user)
      secret = ENV["POSTHOG_SUPPORT_IDENTITY_SECRET"].to_s.strip
      return if secret.empty?

      distinct_id = user.id.to_s
      { distinct_id: distinct_id, identity_hash: OpenSSL::HMAC.hexdigest("SHA256", secret, distinct_id) }
    end
  end
end
