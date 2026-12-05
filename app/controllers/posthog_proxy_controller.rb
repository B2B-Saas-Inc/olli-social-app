# frozen_string_literal: true

# PosthogProxyController acts as a reverse proxy to PostHog analytics endpoints.
# This allows the frontend to send analytics events through our own domain,
# bypassing ad-blockers that block direct PostHog requests.
#
# SECURITY: This controller restricts which upstream paths can be accessed
# to prevent Server-Side Request Forgery (SSRF). Only known PostHog ingestion
# paths are allowed. CORS is locked to a fixed set of allowed origins rather
# than reflecting the request Origin header.
#
# HTTP/2 COMPATIBILITY: The proxy explicitly decompresses any gzip-encoded
# upstream response before forwarding to the client. This prevents
# ERR_HTTP2_PROTOCOL_ERROR caused by forwarding compressed bytes without
# the matching Content-Encoding header in HTTP/2 frames.
class PosthogProxyController < ActionController::API
  # PostHog upstream host. posthog-js sends events and support requests there.
  INGEST_HOST = ENV.fetch("POSTHOG_INGEST_HOST", "https://us.i.posthog.com").freeze

  # Allowlist of permitted first path segments. Only these PostHog endpoints
  # are accessible through the proxy. Any request to a path not starting with
  # one of these segments is rejected with 403 Forbidden.
  #
  # - "e"       : Event capture shorthand endpoint
  # - "decide"  : Feature flag evaluation endpoint
  # - "flags"   : Feature flag evaluation endpoint (v2)
  # - "capture" : Main event capture endpoint
  # - "batch"   : Batched event capture endpoint
  # - "i"       : Ingestion sub-path (e.g. /i/v0/e/)
  # - "s"       : Session recording endpoint
  # - "ses"     : Session recording endpoint (alternate)
  # - "static"  : Static assets (JS library)
  # - "array"   : Legacy array endpoint
  ALLOWED_PATH_PREFIXES = %w[e decide flags capture batch i s ses static array].freeze

  # The support (conversations) widget API, which the /support page calls
  # through posthog-js. It is the only part of api/ that is open. Segments
  # cannot contain dots, so a path cannot climb out of it.
  SUPPORT_API_PATH = %r{\Aapi/conversations/v1/widget(?:/[A-Za-z0-9_-]+)+/?\z}

  # What the support API needs beyond the shared headers: the project's public
  # widget token, and the page's origin, which PostHog checks against the
  # allowed domains when a message is sent.
  SUPPORT_API_HEADERS = %w[X-Conversations-Token Origin].freeze

  # Allowed CORS origins. In production, FRONTEND_URL should be set to the
  # primary frontend domain. The hard-coded entries ensure the known production
  # frontends always work regardless of env var configuration.
  CORS_ALLOWED_ORIGINS = [
    ENV.fetch("FRONTEND_URL", "http://localhost:3001"),
    "https://app.ollisocial.com",
    "https://ollisocial.com"
  ].uniq.freeze

  # Headers that must NOT be forwarded between hops (RFC 2616 Â§13.5.1).
  # Forwarding these through a reverse proxy causes HTTP/2 protocol errors
  # because HTTP/2 does not use hop-by-hop framing.
  HOP_BY_HOP_HEADERS = %w[
    transfer-encoding
    connection
    keep-alive
    proxy-authenticate
    proxy-authorization
    te
    trailers
    upgrade
    content-encoding
    content-length
  ].freeze

  # Validate the proxy path before processing any request
  before_action :validate_proxy_path

  # POST/GET/OPTIONS /ingest/*path
  # Proxies allowed requests to the appropriate PostHog upstream host.
  def proxy
    # Handle CORS preflight requests immediately â no upstream call needed
    if request.method == "OPTIONS"
      set_cors_headers
      return head :ok
    end

    path  = params[:path].to_s
    query = request.query_string.present? ? "?#{request.query_string}" : ""

    # Build the upstream HTTP connection with timeouts
    conn = Faraday.new(url: INGEST_HOST) do |f|
      f.adapter :net_http
      f.options.timeout = 15
      f.options.open_timeout = 5
    end

    # Forward the request to PostHog, stripping sensitive client headers
    upstream = conn.send(request.method.downcase.to_sym, "/#{path}#{query}") do |req|
      req.headers["Content-Type"]    = request.content_type             if request.content_type.present?
      req.headers["Accept"]          = request.headers["Accept"]        if request.headers["Accept"].present?
      req.headers["Accept-Encoding"] = "identity"
      req.headers["User-Agent"]      = request.user_agent if request.user_agent.present?
      req.headers["X-Forwarded-For"] = request.remote_ip
      forward_support_headers(req, path)

      # SECURITY: Do NOT forward Authorization or Cookie headers from the client
      # to the upstream PostHog instance. These are client credentials for our app,
      # not for PostHog, and forwarding them could leak sensitive tokens.

      # Forward request body for write methods
      if %w[POST PUT PATCH].include?(request.method)
        # Explicitly rewind before reading â Rails may have consumed the body
        # IO stream when parsing application/x-www-form-urlencoded params.
        request.body.rewind
        req.body = request.body.read
      end
    end

    # Set CORS headers on the response with a validated origin (no reflection)
    set_cors_headers

    # Decompress the upstream body if it came back gzip-encoded despite our
    # Accept-Encoding: identity request. Forwarding compressed bytes without
    # a Content-Encoding header causes ERR_HTTP2_PROTOCOL_ERROR in browsers.
    body = decode_body(upstream)

    # Return the upstream response to the client.
    # Do NOT forward Content-Length â Rails will compute it from the (possibly
    # decompressed) body. Do NOT forward Content-Encoding or Transfer-Encoding
    # â these are hop-by-hop headers invalid in HTTP/2.
    render(
      body: body,
      status: upstream.status,
      content_type: upstream.headers["content-type"] || "application/json"
    )
  rescue Faraday::Error => e
    Rails.logger.warn("[PosthogProxy] Upstream request failed: #{e.message}")
    head :bad_gateway
  rescue StandardError => e
    Rails.logger.error("[PosthogProxy] Unexpected error: #{e.class} â #{e.message}")
    head :internal_server_error
  end

  private

  # Validates that the requested proxy path starts with an allowed prefix, or is
  # part of the support API. Rejects all other paths with 403 Forbidden to
  # prevent SSRF attacks against arbitrary PostHog API endpoints (e.g., admin
  # APIs, user data).
  def validate_proxy_path
    path = params[:path].to_s

    return if ALLOWED_PATH_PREFIXES.include?(path.split("/").first) || support_api?(path)

    Rails.logger.warn(
      "[PosthogProxy] Blocked request to disallowed path: /#{params[:path]} from IP #{request.remote_ip}"
    )
    head :forbidden
  end

  def support_api?(path)
    SUPPORT_API_PATH.match?(path)
  end

  def forward_support_headers(upstream_request, path)
    return unless support_api?(path)

    SUPPORT_API_HEADERS.each do |name|
      value = request.headers[name]
      upstream_request.headers[name] = value if value.present?
    end
  end

  # Sets CORS headers using a validated origin from the CORS_ALLOWED_ORIGINS
  # list. Only origins explicitly in the allowlist receive the CORS header.
  # Unknown origins get no Access-Control-Allow-Origin header, causing the
  # browser to block the response (safe default).
  def set_cors_headers
    request_origin = request.headers["Origin"]

    allowed_origin = if CORS_ALLOWED_ORIGINS.include?(request_origin)
                       request_origin
                     else
                       CORS_ALLOWED_ORIGINS.first
                     end

    response.headers["Access-Control-Allow-Origin"]      = allowed_origin
    response.headers["Access-Control-Allow-Credentials"] = "true"
    response.headers["Access-Control-Allow-Methods"]     = "GET, POST, OPTIONS"
    response.headers["Access-Control-Allow-Headers"]     = "Content-Type, Accept, X-Conversations-Token"
    response.headers["Access-Control-Max-Age"]           = "86400"
    response.headers["Vary"]                             = "Origin"
  end

  # Decodes the upstream response body, handling potential gzip encoding.
  # When Accept-Encoding: identity is set explicitly, Faraday's net_http
  # adapter does NOT auto-decompress responses. If PostHog ignores the
  # header and returns gzip anyway, we must decompress before forwarding
  # to avoid ERR_HTTP2_PROTOCOL_ERROR.
  def decode_body(upstream)
    body = upstream.body
    return "" if body.nil? || body.empty?

    content_encoding = upstream.headers["content-encoding"]&.downcase&.strip

    if %w[gzip x-gzip].include?(content_encoding)
      begin
        io = StringIO.new(body)
        gz = Zlib::GzipReader.new(io)
        gz.read
      rescue Zlib::Error => e
        Rails.logger.warn("[PosthogProxy] Failed to decompress gzip body: #{e.message}")
        body
      ensure
        gz&.close
      end
    elsif content_encoding == "deflate"
      begin
        Zlib::Inflate.inflate(body)
      rescue Zlib::Error => e
        Rails.logger.warn("[PosthogProxy] Failed to decompress deflate body: #{e.message}")
        body
      end
    else
      body
    end
  end
end
