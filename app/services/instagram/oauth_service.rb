# frozen_string_literal: true

module Instagram
  # Instagram API with Instagram Login. Works for professional accounts
  # (business or creator) and needs no Facebook Page.
  class OAuthService
    AUTHORIZATION_URL = "https://www.instagram.com/oauth/authorize"
    TOKEN_URL = "https://api.instagram.com/oauth/access_token"
    GRAPH_HOST = "https://graph.instagram.com"
    SCOPES = %w[instagram_business_basic instagram_business_content_publish].freeze

    def self.graph_url
      "#{GRAPH_HOST}/#{Meta::OAuthService.version}"
    end

    def initialize
      @client_id = ENV.fetch("INSTAGRAM_APP_ID")
      @client_secret = ENV.fetch("INSTAGRAM_APP_SECRET")
      @redirect_uri = ENV.fetch("INSTAGRAM_REDIRECT_URI")
    end

    def authorization_url(state:)
      params = { client_id: @client_id, redirect_uri: @redirect_uri, response_type: "code",
                 scope: SCOPES.join(","), state: state }
      "#{AUTHORIZATION_URL}?#{params.to_query}"
    end

    # Returns a long-lived (60 day) token.
    def exchange_code(code)
      short = unwrap(Social::Http.post(TOKEN_URL, client_id: @client_id, client_secret: @client_secret,
                                                  grant_type: "authorization_code",
                                                  redirect_uri: @redirect_uri, code: code))
      long = Social::Http.get("#{GRAPH_HOST}/access_token", grant_type: "ig_exchange_token",
                                                            client_secret: @client_secret,
                                                            access_token: short.fetch("access_token"))

      { access_token: long.fetch("access_token"), expires_at: Time.current + long["expires_in"].to_i }
    end

    def profile(token)
      unwrap(Social::Http.get("#{self.class.graph_url}/me",
                              fields: "user_id,username,name,account_type,profile_picture_url",
                              access_token: token))
    end

    private

    # These endpoints answer either with the object or with { "data": [object] }.
    def unwrap(response)
      response["data"].is_a?(Array) ? response["data"].first.to_h : response
    end
  end
end
