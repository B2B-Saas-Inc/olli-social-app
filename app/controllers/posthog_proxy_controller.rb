# frozen_string_literal: true

class PosthogProxyController < ActionController::API
  INGEST_HOST = ENV.fetch("POSTHOG_INGEST_HOST", "https://us.i.posthog.com").freeze
  APP_HOST    = ENV.fetch("POSTHOG_APP_HOST", "https://us.posthog.com").freeze

  def proxy
    # Handle CORS preflight immediately
    if request.method == "OPTIONS"
      origin = request.headers["Origin"]
      response.headers["Access-Control-Allow-Origin"]  = origin.presence || "*"
      response.headers["Access-Control-Allow-Credentials"] = "true" if origin.present?
      response.headers["Access-Control-Allow-Methods"] = "GET, POST, PUT, PATCH, DELETE, OPTIONS, HEAD"
      response.headers["Access-Control-Allow-Headers"] = "Content-Type, Authorization, Accept"
      response.headers["Access-Control-Max-Age"]       = "86400"
      return head :ok
    end

    path  = params[:path].to_s
    query = request.query_string.present? ? "?#{request.query_string}" : ""

    # Conversations and management API calls go to the app host
    host = path.start_with?("api/") ? APP_HOST : INGEST_HOST

    conn = Faraday.new(url: host) do |f|
      f.adapter :net_http
      f.options.timeout = 15
      f.options.open_timeout = 5
    end

    upstream = conn.send(request.method.downcase.to_sym, "/#{path}#{query}") do |req|
      req.headers["Content-Type"]    = request.content_type                    if request.content_type.present?
      req.headers["Authorization"]   = request.headers["Authorization"]        if request.headers["Authorization"].present?
      req.headers["Accept"]          = request.headers["Accept"]               if request.headers["Accept"].present?
      req.headers["Accept-Encoding"] = "identity"
      req.headers["User-Agent"]      = request.user_agent                      if request.user_agent.present?
      req.headers["X-Forwarded-For"] = request.remote_ip
      if %w[POST PUT PATCH].include?(request.method)
        # Explicitly rewind before reading — Rails may have consumed the body
        # IO stream when parsing application/x-www-form-urlencoded params.
        request.body.rewind
        raw = request.body.read
        req.body = raw
      end
    end

    origin = request.headers["Origin"]
    response.headers["Access-Control-Allow-Origin"]      = origin.presence || "*"
    response.headers["Access-Control-Allow-Credentials"] = "true" if origin.present?
    response.headers["Access-Control-Allow-Methods"]     = "GET, POST, PUT, PATCH, DELETE, OPTIONS, HEAD"
    response.headers["Access-Control-Allow-Headers"]     = "Content-Type, Authorization, Accept"
    response.headers["Vary"]                             = "Origin"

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
