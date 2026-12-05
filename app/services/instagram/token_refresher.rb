# frozen_string_literal: true

module Instagram
  # Long-lived Instagram tokens last 60 days and can be extended while valid.
  # Needs no app secret, so it is independent of OAuthService.
  module TokenRefresher
    REFRESH_WINDOW = 14.days

    # Returns a usable token for the integration.
    def self.call(integration)
      expires_at = integration.token_expires_at
      return integration.access_token if expires_at.nil? || expires_at > REFRESH_WINDOW.from_now

      credentials = [integration.access_token, integration.refresh_token]
      if expires_at.past?
        Social::RequireReconnect.call(integration, credentials: credentials)
        raise ReconnectRequiredError, "The Instagram connection expired. Reconnect the account."
      end

      response = Social::Http.get("#{OAuthService::GRAPH_HOST}/refresh_access_token",
                                  grant_type: "ig_refresh_token", access_token: integration.access_token)
      integration.update!(access_token: response.fetch("access_token"),
                          token_expires_at: Time.current + response["expires_in"].to_i)
      integration.access_token
    rescue Faraday::Error => e
      raise ReconnectRequiredError if Meta::TokenError.invalid_token?(e) &&
                                      Social::RequireReconnect.call(integration, credentials: credentials)

      Rails.logger.warn("[Instagram] Token refresh failed for integration #{integration.id}: " \
                        "#{Social::ErrorMessage.from(e)}")
      Rails.error.report(e, handled: true, context: { user_id: integration.user_id, feature: "instagram_token" })
      integration.access_token
    end
  end
end
