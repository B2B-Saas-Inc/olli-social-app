# frozen_string_literal: true

module Twitter
  class OAuthService
    AUTHORIZATION_URL = "https://x.com/i/oauth2/authorize"
    TOKEN_URL = "https://api.x.com/2/oauth2/token"
    SCOPES = "tweet.read tweet.write users.read media.write offline.access"

    # X answers a dead refresh token with invalid_request, which it also uses
    # for a missing parameter, so the description has to be read.
    DEAD_REFRESH_TOKEN = /value passed for the token was invalid/i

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

    # code_verifier must be the one stored with state, or the token exchange fails.
    def authorization_url(state:, code_verifier:, dm_scopes: [])
      params = {
        response_type: "code",
        client_id: @client_id,
        redirect_uri: @redirect_uri,
        scope: ([SCOPES] + (dm_scopes & %w[dm.read dm.write])).join(" "),
        state: state,
        code_challenge: self.class.generate_code_challenge(code_verifier),
        code_challenge_method: "S256"
      }

      "#{AUTHORIZATION_URL}?#{params.to_query}"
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
        username: user_info[:username],
        name: user_info[:name],
        avatar_url: user_info[:avatar_url]
      }
    end

    # Raises ReconnectRequiredError when only a new sign-in can fix it; marking
    # the connection is left to the caller, which holds a lock on it here. Any
    # other failure is reported and raised as it is.
    def refresh_token(integration)
      raise ReconnectRequiredError if integration.refresh_token.blank?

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
    rescue Faraday::Error => e
      handle_refresh_failure(integration, e)
    end

    private

    def handle_refresh_failure(integration, error)
      answer = x_answer(error)
      Rails.logger.warn("[Twitter::OAuthService] Token refresh failed for integration #{integration.id}: #{answer}")

      raise ReconnectRequiredError if dead_refresh_token?(answer)

      Rails.error.report(error, handled: true, context: answer.merge(
        user_id: integration.user_id, workspace_id: integration.workspace_id,
        integration_id: integration.id, feature: "x_token_refresh"
      ))
      raise error
    end

    # What X said, without anything that was sent to it. Its OAuth faults carry
    # error and error_description, its other ones title and detail.
    def x_answer(error)
      body = JSON.parse(error.response_body.to_s)
      body = {} unless body.is_a?(Hash)

      { x_status: error.response_status, x_error: (body["error"] || body["title"]).to_s.truncate(100),
        x_error_description: (body["error_description"] || body["detail"]).to_s.truncate(200) }
    rescue JSON::ParserError
      { x_status: error.response_status, x_error: "", x_error_description: "" }
    end

    # Anything else, wrong app credentials included, says nothing about this
    # connection and must not send customers off to reconnect.
    def dead_refresh_token?(answer)
      return false unless answer[:x_status] == 400

      case answer[:x_error]
      when "invalid_grant" then true
      when "invalid_request" then answer[:x_error_description].match?(DEAD_REFRESH_TOKEN)
      else false
      end
    end

    def fetch_user_info(access_token)
      response = token_connection.get("https://api.x.com/2/users/me", "user.fields" => "profile_image_url") do |req|
        req.headers["Authorization"] = "Bearer #{access_token}"
      end

      data = JSON.parse(response.body).fetch("data")
      {
        id: data.fetch("id"),
        username: data["username"],
        name: data["name"],
        avatar_url: data["profile_image_url"]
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
