# frozen_string_literal: true

# PosthogProxyController acts as a reverse proxy to PostHog analytics endpoints.
# This allows the frontend to send analytics events through our own domain,
# bypassing ad-blockers that block direct PostHog requests.
#
# SECURITY: This controller restricts which upstream paths can be accessed
# to prevent Server-Side Request Forgery (SSRF). Only known PostHog ingestion
# paths are allowed. CORS is locked to the configured FRONTEND_URL rather
# than reflecting the request Origin header.
class PosthogProxyController < ActionController::API
  # PostHog upstream hosts for ingestion and app API calls
  INGEST_HOST = ENV.fetch("POSTHOG_INGEST_HOST", "https://us.i.posthog.com").freeze
  APP_HOST    = ENV.fetch("POSTHOG_APP_HOST", "https://us.posthog.com").freeze

  # Allowlist of permitted first path segments. Only these PostHog endpoints
  # are accessible through the proxy. Any request to a path not starting with
  # one of these segments is rejected with 403 Forbidden.
  #
  # - "e"       : Event capture shorthand endpoint
  # - "decide"  : Feature flag evaluation endpoint
  # - "capture" : Main event capture endpoint
  # - "static"  : Static assets (JS library)
  # - "s"       : Session recording endpoint
  # - "ses"     : Session recording endpoint (alternate)
  # - "batch"   : Batched event capture endpoint
  ALLOWED_PATH_PREFIXES = %w[e decide capture static s ses batch].freeze

  # The allowed CORS origin, loaded from environment. Falls back to localhost
  # for development. In production, this must be set to the real frontend URL.
  CORS_ALLOWED_ORIGIN = ENV.fetch("FRONTEND_URL", "http://localhost:3001").freeze

  # Validate the proxy path before processing any request
  before_action :validate_proxy_path

  # POST/GET /ingest/*path
  # Proxies allowed requests to the appropriate PostHog upstream host.
  def proxy
    # Handle CORS preflight requests immediately
    if request.method == "OPTIONS"
      set_cors_headers
      return head :ok
    end

    path  = params[:path].to_s
    query = request.query_string.present? ? "?#{request.query_string}" : ""

    # Route API management calls to the app host, everything else to ingest
    host = path.start_with?("api/") ? APP_HOST : INGEST_HOST

    # Build the upstream HTTP connection with timeouts
    conn = Faraday.new(url: host) do |f|
      f.adapter :net_http
      f.options.timeout = 15
      f.options.open_timeout = 5
    end

    # Forward the request to PostHog, stripping sensitive client headers
    upstream = conn.send(request.method.downcase.to_sym, "/#{path}#{query}") do |req|
      req.headers["Content-Type"]    = request.content_type                    if request.content_type.present?
      req.headers["Accept"]          = request.headers["Accept"]               if request.headers["Accept"].present?
      req.headers["Accept-Encoding"] = "identity"
      req.headers["User-Agent"]      = request.user_agent                      if request.user_agent.present?
      req.headers["X-Forwarded-For"] = request.remote_ip

      # SECURITY: Do NOT forward Authorization or Cookie headers from the client
      # to the upstream PostHog instance. These are client credentials for our app,
      # not for PostHog, and forwarding them could leak sensitive tokens.

      # Forward request body for write methods
      if %w[POST PUT PATCH].include?(request.method)
        # Explicitly rewind before reading -- Rails may have consumed the body
        # IO stream when parsing application/x-www-form-urlencoded params.
        request.body.rewind
        raw = request.body.read
        req.body = raw
      end
    end

    # Set CORS headers on the response with a fixed origin (no reflection)
    set_cors_headers

    # Return the upstream response to the client
    render(
      body:         upstream.body,
      status:       upstream.status,
      content_type: upstream.headers["content-type"] || "application/octet-stream"
    )
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogProxy] Upstream request failed: #{e.message}")
    render body: "Bad Gateway", status: :bad_gateway, content_type: "text/plain"
  end

  private

  # Validates that the requested proxy path starts with an allowed prefix.
  # Rejects all other paths with 403 Forbidden to prevent SSRF attacks
  # against arbitrary PostHog API endpoints (e.g., admin APIs, user data).
  def validate_proxy_path
    first_segment = params[:path].to_s.split("/").first

    unless ALLOWED_PATH_PREFIXES.include?(first_segment)
      Rails.logger.warn(
        "[PosthogProxy] Blocked request to disallowed path: /#{params[:path]} from IP #{request.remote_ip}"
      )
      head :forbidden
    end
  end

  # Sets CORS headers using a fixed origin from the FRONTEND_URL environment
  # variable. This prevents CORS reflection attacks where an attacker's domain
  # could be echoed back in Access-Control-Allow-Origin.
  def set_cors_headers
    response.headers["Access-Control-Allow-Origin"]      = CORS_ALLOWED_ORIGIN
    response.headers["Access-Control-Allow-Credentials"] = "true"
    response.headers["Access-Control-Allow-Methods"]     = "GET, POST, OPTIONS"
    response.headers["Access-Control-Allow-Headers"]     = "Content-Type, Accept"
    response.headers["Access-Control-Max-Age"]           = "86400"
    response.headers["Vary"]                             = "Origin"
  end
end
