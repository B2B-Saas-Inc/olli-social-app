# frozen_string_literal: true

module Bluesky
  # A signed-in Bluesky connection: its DPoP key and an access token that is
  # refreshed first when due. The row lock keeps two jobs from spending the
  # same single-use refresh token.
  class Session
    attr_reader :oauth, :token

    def initialize(integration, did)
      @integration = integration
      @did = did
    end

    def connect!
      @integration.with_lock do
        pem, refresh = JSON.parse(@integration.refresh_token)
        @oauth = OAuthService.new(pem)
        if @integration.token_expires_soon?
          tokens = @oauth.tokens(grant_type: "refresh_token", refresh_token: refresh)
          raise Social::PublishError, OAuthService::ERROR unless tokens["sub"] == @did

          @integration.update!(access_token: tokens.fetch("access_token"), refresh_token: [pem, tokens.fetch("refresh_token")].to_json,
                               token_expires_at: Integer(tokens.fetch("expires_in")).seconds.from_now,
                               scopes: tokens.fetch("scope", "").split)
        end
        @token = @integration.access_token
      end
      self
    end
  end
end
