# frozen_string_literal: true

class PosthogProxyController < ActionController::API
  POSTHOG_HOST = ENV.fetch("POSTHOG_HOST", "https://us.i.posthog.com").freeze

  def proxy
    path = params[:path] || ""
    query = request.query_string.present? ? "?#{request.query_string}" : ""
    target_url = "#{POSTHOG_HOST}/#{path}#{query}"

    conn = Faraday.new do |f|
      f.adapter :net_http
      f.options.timeout = 15
      f.options.open_timeout = 5
    end

    upstream_response = conn.send(request.method.downcase.to_sym) do |req|
      req.url target_url

      req.headers["Content-Type"]     = request.content_type          if request.content_type.present?
      req.headers["Content-Encoding"] = request.headers["Content-Encoding"] if request.headers["Content-Encoding"].present?
      req.headers["Accept"]           = request.headers["Accept"]     if request.headers["Accept"].present?
      req.headers["Accept-Encoding"]  = "identity"  # prevent upstream from gzip-encoding response
      req.headers["User-Agent"]       = request.user_agent            if request.user_agent.present?
      req.headers["X-Forwarded-For"]  = request.remote_ip

      req.body = request.raw_post if %w[POST PUT PATCH].include?(request.method)
    end

    upstream_body        = upstream_response.body.to_s
    upstream_status      = upstream_response.status.to_i
    upstream_content     = upstream_response.headers["content-type"] || "application/octet-stream"

    self.response_body   = upstream_body
    self.status          = upstream_status
    self.content_type    = upstream_content

  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogProxy] #{e.message}")
    self.response_body = "Bad Gateway"
    self.status        = :bad_gateway
    self.content_type  = "text/plain"
  end
end
