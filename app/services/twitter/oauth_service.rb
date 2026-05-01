# frozen_string_literal: true

module Twitter
  class OAuthService
    AUTHORIZATION_URL = "https://twitter.com/i/oauth2/authorize"
    TOKEN_URL = "https://api.twitter.com/2/oauth2/token"
    SCOPES = "tweet.read tweet.write users.read offline.access"

    def initialize
      @client_id = ENV.fetch("TWITTER_CLIENT_ID")
      @client_secret = ENV.fetch("TWITTER_CLIENT_SECRET")
      @redirect_uri = ENV.fetch("TWITTER_REDIRECT_URI")
    end

    def self.generate_code_verifier
      SecureRandom.urlsafe_base64(32)
    end

    def self.generate_code_challenge(verifier)
      Base64.urlsafe_encode64(
        Digest::SHA256.digest(verifier),
        padding: false
      )
    end

    def authorization_url(state:)
      code_verifier = state_data_code_verifier(state)
      code_challenge = self.class.generate_code_challenge(code_verifier)

      params = {
        response_type: "code",
        client_id: @client_id,
        redirect_uri: @redirect_uri,
        scope: SCOPES,
        state: state,
        code_challenge: code_challenge,
        code_challenge_method: "S256"
      }

      {
        url: "#{AUTHORIZATION_URL}?#{params.to_query}",
        state: state
      }
    end

    def exchange_code(code:, code_verifier:)
      response = token_connection.post(TOKEN_URL) do |req|
        req.headers["Content-Type"] = "application/x-www-form-urlencoded"
        req.headers["Authorization"] = "Basic #{Base64.strict_encode64("#{@client_id}:#{@client_secret}")}"
        req.body = URI.encode_www_form(
          grant_type: "authorization_code",
          code: code,
          redirect_uri: @redirect_uri,
          code_verifier: code_verifier
        )
      end

      data = JSON.parse(response.body)
      raise "Twitter OAuth error: #{data["error_description"] || data["error"]}" if data["error"]

      # Fetch user info to get user_id and username
      user_info = fetch_user_info(data["access_token"])

      {
        access_token: data["access_token"],
        refresh_token: data["refresh_token"],
        expires_at: Time.current + data["expires_in"].to_i.seconds,
        scope: data["scope"],
        user_id: user_info[:id],
        username: user_info[:username]
      }
    end

    def refresh_token(integration)
      response = token_connection.post(TOKEN_URL) do |req|
        req.headers["Content-Type"] = "application/x-www-form-urlencoded"
        req.headers["Authorization"] = "Basic #{Base64.strict_encode64("#{@client_id}:#{@client_secret}")}"
        req.body = URI.encode_www_form(
          grant_type: "refresh_token",
          refresh_token: integration.refresh_token
        )
      end

      data = JSON.parse(response.body)
      raise "Twitter token refresh error: #{data["error_description"] || data["error"]}" if data["error"]

      integration.update!(
        access_token: data["access_token"],
        refresh_token: data["refresh_token"] || integration.refresh_token,
        token_expires_at: Time.current + data["expires_in"].to_i.seconds
      )

      data["access_token"]
    end

    private

    def state_data_code_verifier(state)
      # Extract code_verifier from the state if it was embedded
      # The state is encoded by the base controller
      state.is_a?(String) ? self.class.generate_code_verifier : state
    end

    def fetch_user_info(access_token)
      response = Faraday.get("https://api.twitter.com/2/users/me") do |req|
        req.headers["Authorization"] = "Bearer #{access_token}"
      end

      data = JSON.parse(response.body)
      {
        id: data.dig("data", "id"),
        username: data.dig("data", "username"),
        name: data.dig("data", "name")
      }
    end

    def token_connection
      Faraday.new do |conn|
        conn.response :raise_error
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
