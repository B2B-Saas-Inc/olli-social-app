# frozen_string_literal: true

class PosthogProxyController < ActionController::API
  POSTHOG_HOST = ENV.fetch("POSTHOG_HOST", "https://us.i.posthog.com").freeze

  def proxy
    path   = params[:path].to_s
    query  = request.query_string.present? ? "?#{request.query_string}" : ""
    target = "#{POSTHOG_HOST}/#{path}#{query}"

    conn = Faraday.new(url: POSTHOG_HOST) do |f|
      f.adapter :net_http
      f.options.timeout = 15
      f.options.open_timeout = 5
    end

    upstream = conn.send(request.method.downcase.to_sym, "/#{path}#{query}") do |req|
      req.headers["Content-Type"]    = request.content_type           if request.content_type.present?
      req.headers["Content-Encoding"]= request.headers["Content-Encoding"] if request.headers["Content-Encoding"].present?
      req.headers["Accept"]          = request.headers["Accept"]      if request.headers["Accept"].present?
      req.headers["Accept-Encoding"] = "identity"
      req.headers["User-Agent"]      = request.user_agent             if request.user_agent.present?
      req.headers["X-Forwarded-For"] = request.remote_ip
      req.body = request.raw_post if %w[POST PUT PATCH].include?(request.method)
    end

    render(
      body:         upstream.body,
      status:       upstream.status,
      content_type: upstream.headers["content-type"] || "application/octet-stream"
    )
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogProxy] #{e.message}")
    render body: "Bad Gateway", status: :bad_gateway, content_type: "text/plain"
  end
end
