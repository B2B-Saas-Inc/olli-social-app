# frozen_string_literal: true

module Slack
  class OAuthService
    AUTHORIZATION_URL = "https://slack.com/oauth/v2/authorize"
    TOKEN_URL = "https://slack.com/api/oauth.v2.access"
    # users:read.email and im:write are what a notification DM takes: finding the
    # member by email, then opening the DM. The Slack app's settings must list
    # every scope here too.
    BOT_SCOPES = "channels:read,channels:history,chat:write,chat:write.public,commands,im:write," \
                 "incoming-webhook,users:read,users:read.email"
    USER_SCOPES = "channels:read,chat:write"

    def initialize
      @client_id = ENV.fetch("SLACK_CLIENT_ID")
      @client_secret = ENV.fetch("SLACK_CLIENT_SECRET")
      @redirect_uri = ENV.fetch("SLACK_REDIRECT_URI")
    end

    def authorization_url(state:)
      params = {
        client_id: @client_id,
        redirect_uri: @redirect_uri,
        state: state,
        scope: BOT_SCOPES,
        user_scope: USER_SCOPES
      }

      "#{AUTHORIZATION_URL}?#{params.to_query}"
    end

    def exchange_code(code)
      response = token_connection.post(TOKEN_URL) do |req|
        req.body = {
          client_id: @client_id,
          client_secret: @client_secret,
          code: code,
          redirect_uri: @redirect_uri
        }
      end

      data = JSON.parse(response.body)
      # PublishError: Slack's error code is safe to show on the Settings page.
      raise ::Social::PublishError, "Slack OAuth error: #{data["error"]}" unless data["ok"]

      {
        access_token: data["access_token"],
        refresh_token: data["refresh_token"],
        expires_at: data["expires_in"] ? Time.current + data["expires_in"].to_i.seconds : nil,
        scope: data["scope"],
        team_id: data.dig("team", "id"),
        team_name: data.dig("team", "name"),
        bot_user_id: data["bot_user_id"],
        authed_user_id: data.dig("authed_user", "id")
      }
    end

    private

    def token_connection
      Faraday.new do |conn|
        conn.request :url_encoded
        conn.response :raise_error
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
