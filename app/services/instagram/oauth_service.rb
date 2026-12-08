# frozen_string_literal: true

module Instagram
  # Instagram API with Unified Login, which is built on Facebook Login for
  # Business. The member picks a business portfolio and the professional
  # accounts to share, and one business token covers all of them. No Facebook
  # Page is needed.
  class OAuthService
    # What the login configuration must request. Meta takes them from the saved
    # configuration, so they are not sent with the sign-in.
    SCOPES = %w[instagram_basic instagram_content_publish instagram_manage_comments].freeze
    # Optional: post views and shares. Add it to the login configuration once
    # Meta approves it; connections made before then read likes and comments only.
    INSIGHTS_SCOPE = "instagram_manage_insights"
    MAX_ACCOUNT_REQUESTS = 10

    def self.graph_url
      Meta::OAuthService.graph_url
    end

    # The Meta app is the one Facebook Pages use, not an Instagram app id.
    def initialize
      @client_id = ENV.fetch("FACEBOOK_APP_ID")
      @client_secret = ENV.fetch("FACEBOOK_APP_SECRET")
      @config_id = ENV.fetch("INSTAGRAM_LOGIN_CONFIG_ID")
      @redirect_uri = ENV.fetch("INSTAGRAM_REDIRECT_URI")
    end

    def authorization_url(state:)
      params = { client_id: @client_id, config_id: @config_id, redirect_uri: @redirect_uri,
                 response_type: "code", state: state }
      "https://www.facebook.com/#{Meta::OAuthService.version}/dialog/oauth?#{params.to_query}"
    end

    # The configuration decides whether the token expires. One that does cannot
    # be extended here: the member has to connect again.
    def exchange_code(code)
      response = Social::Http.get("#{self.class.graph_url}/oauth/access_token",
                                  client_id: @client_id, client_secret: @client_secret,
                                  redirect_uri: @redirect_uri, code: code)
      expires_in = response["expires_in"].to_i

      { access_token: response.fetch("access_token"),
        expires_at: (Time.current + expires_in if expires_in.positive?) }
    end

    # The business portfolio the token acts for.
    def business_id(token)
      Social::Http.get("#{self.class.graph_url}/me", fields: "client_business_id",
                                                     access_token: token)["client_business_id"].to_s
    end

    # The professional accounts shared with the token.
    def accounts(token)
      url = "#{self.class.graph_url}/me/assigned_instagram_accounts"
      params = { fields: "id,username", limit: 100, access_token: token }
      accounts = []

      MAX_ACCOUNT_REQUESTS.times do
        response = Social::Http.get(url, params)
        accounts.concat(response["data"] || [])
        url = response.dig("paging", "next")
        break if url.blank?

        params = {}
      end

      accounts.map { |account| account.merge(details(account.fetch("id"), token)) }
    end

    private

    # A name and picture are nice to have: the account connects without them.
    def details(account_id, token)
      Social::Http.get("#{self.class.graph_url}/#{account_id}",
                       fields: "username,name,profile_picture_url", access_token: token)
                  .slice("username", "name", "profile_picture_url")
    rescue Faraday::Error, JSON::ParserError => e
      Rails.logger.warn("[Instagram] Profile lookup failed for account #{account_id}: #{e.class}")
      {}
    end
  end
end
