# frozen_string_literal: true

module Instagram
  # A business token lasts as long as its login configuration says, often for
  # good. One with an end date cannot be extended, so once it passes only a new
  # sign-in helps.
  module ConnectionToken
    # Returns a usable token for the integration.
    def self.call(integration)
      return integration.access_token unless integration.token_expires_at&.past?

      Social::RequireReconnect.call(integration,
                                    credentials: [integration.access_token, integration.refresh_token])
      raise ReconnectRequiredError, "The Instagram connection expired. Reconnect the account."
    end
  end
end
