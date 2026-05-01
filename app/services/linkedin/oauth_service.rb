# frozen_string_literal: true

module Linkedin
  class OAuthService
    AUTHORIZATION_URL = "https://www.linkedin.com/oauth/v2/authorization"
    TOKEN_URL = "https://www.linkedin.com/oauth/v2/accessToken"
    SCOPES = %w[
      r_basicprofile
      w_member_social
      r_member_postAnalytics
      r_member_profileAnalytics
      r_organization_social
      r_organization_social_feed
      r_organization_followers
      rw_organization_admin
      w_organization_social
      w_organization_social_feed
      w_member_social_feed
      r_1st_connections_size
    ].join(" ")

    def initialize
      @client_id = ENV.fetch("LINKEDIN_CLIENT_ID")
      @client_secret = ENV.fetch("LINKEDIN_CLIENT_SECRET")
      @redirect_uri = ENV.fetch("LINKEDIN_REDIRECT_URI")
    end

    def authorization_url(state:)
      params = {
        response_type: "code",
        client_id: @client_id,
        redirect_uri: @redirect_uri,
        state: state,
        scope: SCOPES
      }

      "#{AUTHORIZATION_URL}?#{params.to_query}"
    end

    def exchange_code(code)
      response = token_connection.post(TOKEN_URL) do |req|
        req.body = {
          grant_type: "authorization_code",
          code: code,
          client_id: @client_id,
          client_secret: @client_secret,
          redirect_uri: @redirect_uri
        }
      end

      data = JSON.parse(response.body)
      raise "LinkedIn OAuth error: #{data["error_description"] || data["error"]}" if data["error"]

      {
        access_token: data["access_token"],
        refresh_token: data["refresh_token"],
        expires_at: Time.current + data["expires_in"].to_i.seconds,
        scope: data["scope"]
      }
    end

    def refresh_token(integration)
      response = token_connection.post(TOKEN_URL) do |req|
        req.body = {
          grant_type: "refresh_token",
          refresh_token: integration.refresh_token,
          client_id: @client_id,
          client_secret: @client_secret
        }
      end

      data = JSON.parse(response.body)
      raise "LinkedIn token refresh error: #{data["error_description"] || data["error"]}" if data["error"]

      integration.update!(
        access_token: data["access_token"],
        refresh_token: data["refresh_token"] || integration.refresh_token,
        token_expires_at: Time.current + data["expires_in"].to_i.seconds
      )

      data["access_token"]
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
