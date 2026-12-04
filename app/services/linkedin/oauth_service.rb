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

    # LinkedIn answers a dead refresh token with invalid_request, which it also
    # uses for a missing parameter, so the description has to be read.
    DEAD_REFRESH_TOKEN = /refresh token is invalid, expired,? or revoked/i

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

    # Raises ReconnectRequiredError, after marking the connection, when only a
    # new sign-in can fix it. Any other failure is reported and raised as it is.
    def refresh_token(integration)
      credentials = [integration.access_token, integration.refresh_token]

      if integration.refresh_token.blank?
        ::Social::RequireReconnect.call(integration, credentials: credentials)
        raise ReconnectRequiredError
      end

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
    rescue Faraday::Error => e
      handle_refresh_failure(integration, credentials, e)
    end

    private

    def handle_refresh_failure(integration, credentials, error)
      answer = linkedin_answer(error)
      Rails.logger.warn("[Linkedin::OAuthService] Token refresh failed for integration #{integration.id}: #{answer}")

      raise ReconnectRequiredError if dead_refresh_token?(answer) &&
                                      ::Social::RequireReconnect.call(integration, credentials: credentials)

      Rails.error.report(error, handled: true, context: answer.merge(
        user_id: integration.user_id, workspace_id: integration.workspace_id,
        integration_id: integration.id, feature: "linkedin_token_refresh"
      ))
      raise error
    end

    # What LinkedIn said, without anything that was sent to it.
    def linkedin_answer(error)
      body = JSON.parse(error.response_body.to_s)
      body = {} unless body.is_a?(Hash)

      { linkedin_status: error.response_status, linkedin_error: body["error"].to_s.truncate(100),
        linkedin_error_description: body["error_description"].to_s.truncate(200) }
    rescue JSON::ParserError
      { linkedin_status: error.response_status, linkedin_error: "", linkedin_error_description: "" }
    end

    # Anything else, a wrong client secret included, says nothing about this
    # connection and must not send customers off to reconnect.
    def dead_refresh_token?(answer)
      return false unless answer[:linkedin_status] == 400

      case answer[:linkedin_error]
      when "invalid_grant" then true
      when "invalid_request" then answer[:linkedin_error_description].match?(DEAD_REFRESH_TOKEN)
      else false
      end
    end

    def token_connection
      Faraday.new do |conn|
        conn.request :url_encoded
        conn.response :raise_error
        conn.adapter Faraday.default_adapter
      end
    end
  end
end
