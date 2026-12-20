# frozen_string_literal: true

module Figma
  # Figma's OAuth 2 sign-in (developers.figma.com/docs/rest-api/oauth-apps):
  # the app's id and secret go in a Basic header, and PKCE (S256) is used.
  # The Figma app must list both scopes and the redirect address below.
  class OAuthService
    AUTHORIZATION_URL = "https://www.figma.com/oauth"
    TOKEN_URL = "https://api.figma.com/v1/oauth/token"
    REFRESH_URL = "https://api.figma.com/v1/oauth/refresh"
    # Reading a file's layers and pictures, and the person's Figma name.
    SCOPES = "file_content:read current_user:read"
    ENV_KEYS = %w[FIGMA_CLIENT_ID FIGMA_CLIENT_SECRET FIGMA_REDIRECT_URI].freeze

    def self.configured?
      ENV_KEYS.all? { |key| ENV[key].present? }
    end

    # A new PKCE verifier and the challenge sent to Figma for it.
    def self.pkce_pair
      verifier = SecureRandom.urlsafe_base64(64)
      [verifier, Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false)]
    end

    def initialize
      @client_id = ENV.fetch("FIGMA_CLIENT_ID")
      @client_secret = ENV.fetch("FIGMA_CLIENT_SECRET")
      @redirect_uri = ENV.fetch("FIGMA_REDIRECT_URI")
    end

    def authorization_url(state:, code_challenge:)
      params = { client_id: @client_id, redirect_uri: @redirect_uri, scope: SCOPES, state: state, response_type: "code",
                 code_challenge: code_challenge, code_challenge_method: "S256" }
      "#{AUTHORIZATION_URL}?#{params.to_query}"
    end

    # Figma's code lasts 30 seconds, so this runs as soon as the browser returns.
    def exchange_code(code, code_verifier:)
      tokens(TOKEN_URL, redirect_uri: @redirect_uri, code: code, grant_type: "authorization_code", code_verifier: code_verifier)
    end

    # A new access token. Figma keeps the same refresh token.
    def refresh(refresh_token)
      tokens(REFRESH_URL, refresh_token: refresh_token)
    end

    private

    def tokens(url, body)
      response = connection.post(url) { |request| request.body = body }
      data = JSON.parse(response.body)
      {
        access_token: data.fetch("access_token"), refresh_token: data["refresh_token"],
        expires_at: data["expires_in"] && (Time.current + data["expires_in"].to_i.seconds),
        user_id: (data["user_id_string"] || data["user_id"])&.to_s
      }
    rescue Faraday::Error, JSON::ParserError, KeyError
      raise Error, "Figma did not complete the sign-in. Try connecting again."
    end

    def connection
      Faraday.new do |conn|
        conn.request :authorization, :basic, @client_id, @client_secret
        conn.request :url_encoded
        conn.response :raise_error
        conn.options.timeout = 15
        conn.options.open_timeout = 5
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
