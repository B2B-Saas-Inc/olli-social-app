# frozen_string_literal: true

module Threads
  class OAuthService
    GRAPH = "https://graph.threads.com"
    API = "#{GRAPH}/v1.0".freeze
    SCOPES = %w[threads_basic threads_content_publish threads_manage_insights].freeze

    def self.authorization_url(state, extra: [])
      params = { client_id: ENV.fetch("THREADS_APP_ID"), redirect_uri: ENV.fetch("THREADS_REDIRECT_URI"),
                 response_type: "code", scope: (SCOPES | extra).join(","), state: state }
      "https://threads.com/oauth/authorize?#{params.to_query}"
    end

    # Trades the callback code for a long-lived token. Meta's reason for a
    # refusal is logged with the step that failed; tokens, codes and the
    # secret never are (the long-lived exchange sends the secret in its URL).
    def self.exchange(code)
      step = "code_exchange"
      short = Social::Http.post("#{GRAPH}/oauth/access_token", client_id: ENV.fetch("THREADS_APP_ID"),
                                                               client_secret: ENV.fetch("THREADS_APP_SECRET"), grant_type: "authorization_code",
                                                               redirect_uri: ENV.fetch("THREADS_REDIRECT_URI"), code: code)
      step = "long_lived_exchange"
      long = Social::Http.get("#{GRAPH}/access_token", grant_type: "th_exchange_token",
                                                       client_secret: ENV.fetch("THREADS_APP_SECRET"), access_token: short.fetch("access_token"))
      token = long.fetch("access_token")
      step = "profile"
      profile = Social::Http.get("#{API}/me", fields: "id,username", access_token: token)
      raise Social::PublishError, "Threads profile did not match the sign-in." unless profile.fetch("id").to_s == short.fetch("user_id").to_s

      [profile, token, Integer(long.fetch("expires_in")).seconds.from_now]
    rescue Faraday::Error, JSON::ParserError, KeyError, ArgumentError => e
      Rails.logger.error("[Threads] sign-in failed at #{step}: #{failure_detail(e)}")
      raise Social::PublishError, "Threads sign-in failed. Reconnect this profile.", cause: nil
    end

    # Meta's error fields only: status, type, code, subcode, message, trace id.
    def self.failure_detail(error)
      return error.class.name unless error.is_a?(Faraday::Error)

      body = JSON.parse(error.response_body.to_s)["error"] || {}
      detail = { status: error.response_status, type: body["type"], code: body["code"], subcode: body["error_subcode"],
                 message: body["message"], fbtrace_id: body["fbtrace_id"] }.compact
      detail.map { |key, value| "#{key}=#{value.to_s.truncate(300)}" }.join(" ").presence || error.class.name
    rescue JSON::ParserError, TypeError
      "#{error.class.name} status=#{error.response_status}"
    end
  end
end
