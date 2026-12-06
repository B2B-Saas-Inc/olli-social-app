# frozen_string_literal: true

module Threads
  class OAuthService
    GRAPH = "https://graph.threads.com"
    API = "#{GRAPH}/v1.0".freeze
    SCOPES = %w[threads_basic threads_content_publish].freeze

    def self.approved?(workspace_id, profile_id)
      ENV.fetch("THREADS_PUBLISH_ACCOUNTS", "").split(",").include?("#{workspace_id}:#{profile_id}")
    end

    def self.authorization_url(state)
      params = { client_id: ENV.fetch("THREADS_APP_ID"), redirect_uri: ENV.fetch("THREADS_REDIRECT_URI"),
                 response_type: "code", scope: SCOPES.join(","), state: state }
      "https://threads.com/oauth/authorize?#{params.to_query}"
    end

    def self.exchange(code)
      short = Social::Http.post("#{GRAPH}/oauth/access_token", client_id: ENV.fetch("THREADS_APP_ID"),
                                                               client_secret: ENV.fetch("THREADS_APP_SECRET"), grant_type: "authorization_code",
                                                               redirect_uri: ENV.fetch("THREADS_REDIRECT_URI"), code: code)
      long = Social::Http.get("#{GRAPH}/access_token", grant_type: "th_exchange_token",
                                                       client_secret: ENV.fetch("THREADS_APP_SECRET"), access_token: short.fetch("access_token"))
      token = long.fetch("access_token")
      profile = Social::Http.get("#{API}/me", fields: "id,username", access_token: token)
      raise Social::PublishError, "Threads profile did not match the sign-in." unless profile.fetch("id").to_s == short.fetch("user_id").to_s

      [profile, token, Integer(long.fetch("expires_in")).seconds.from_now]
    rescue Faraday::Error, JSON::ParserError, KeyError, ArgumentError
      raise Social::PublishError, "Threads sign-in failed. Reconnect the approved profile.", cause: nil
    end
  end
end
