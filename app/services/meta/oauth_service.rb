# frozen_string_literal: true

module Meta
  # Facebook Login, used to reach the Pages a person manages.
  class OAuthService
    DEFAULT_VERSION = "v27.0"
    # pages_read_user_content: Meta can refuse a post's comment count without it.
    SCOPES = %w[pages_show_list pages_read_engagement pages_read_user_content pages_manage_posts pages_manage_engagement].freeze
    MAX_PAGE_REQUESTS = 10

    def self.version
      ENV.fetch("META_GRAPH_VERSION", DEFAULT_VERSION)
    end

    def self.graph_url
      "https://graph.facebook.com/#{version}"
    end

    # A login configuration requests permissions; it does not prove the user granted them.
    def self.granted_scopes(token)
      Social::Http.get("#{graph_url}/me/permissions", access_token: token).fetch("data", [])
                  .select { |entry| entry["status"] == "granted" }.pluck("permission")
    rescue Faraday::Error, JSON::ParserError
      [] # Publishing still works; optional engagement controls stay unavailable.
    end

    def initialize
      @client_id = ENV.fetch("FACEBOOK_APP_ID")
      @client_secret = ENV.fetch("FACEBOOK_APP_SECRET")
      @redirect_uri = ENV.fetch("FACEBOOK_REDIRECT_URI")
    end

    def authorization_url(state:)
      params = { client_id: @client_id, redirect_uri: @redirect_uri, state: state,
                 response_type: "code" }
      # Facebook Login for Business names its permissions in a saved
      # configuration. Classic Facebook Login takes them in the request.
      config_id = ENV["FACEBOOK_LOGIN_CONFIG_ID"].presence
      config_id ? params[:config_id] = config_id : params[:scope] = SCOPES.join(",")
      "https://www.facebook.com/#{self.class.version}/dialog/oauth?#{params.to_query}"
    end

    # Returns a long-lived user token. Page tokens derived from it do not expire.
    def exchange_code(code)
      short = Social::Http.get("#{self.class.graph_url}/oauth/access_token",
                               client_id: @client_id, client_secret: @client_secret,
                               redirect_uri: @redirect_uri, code: code)
      long = Social::Http.get("#{self.class.graph_url}/oauth/access_token",
                              grant_type: "fb_exchange_token", client_id: @client_id,
                              client_secret: @client_secret, fb_exchange_token: short.fetch("access_token"))

      expires_in = long["expires_in"].to_i
      { access_token: long.fetch("access_token"),
        expires_at: (Time.current + expires_in if expires_in.positive?) }
    end

    def profile(user_token)
      Social::Http.get("#{self.class.graph_url}/me", fields: "id,name", access_token: user_token)
    end

    def pages(user_token)
      url = "#{self.class.graph_url}/me/accounts"
      params = { fields: "id,name,username,access_token,tasks,picture{url}", limit: 100, access_token: user_token }
      pages = []

      MAX_PAGE_REQUESTS.times do
        response = Social::Http.get(url, params)
        pages.concat(response["data"] || [])
        url = response.dig("paging", "next")
        break if url.blank?

        params = {}
      end

      pages.select { |page| page["access_token"].present? && can_post?(page) }
    end

    private

    def can_post?(page)
      page["tasks"].blank? || page["tasks"].include?("CREATE_CONTENT")
    end
  end
end
