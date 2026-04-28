# frozen_string_literal: true

# Rack::Attack configuration for API rate limiting.
# Protects public/unauthenticated endpoints from brute-force attacks,
# credential stuffing, and abuse. Throttles are applied by client IP.
#
# Rate limits:
#   - Auth endpoints (login, signup, password reset): 5 req/min per IP
#   - Other public endpoints (contact sales, pixel, webhooks): 10 req/min per IP
#   - Extension API: 60 req/min per IP
#   - General API (authenticated): 300 req/5 min per IP
#   - Login by email: 5 req/min per email (prevents credential stuffing)
class Rack::Attack

  ### Authentication Endpoints ###
  # These are the highest-risk targets for brute-force attacks.
  # Strict limit: 5 requests per minute per IP.

  # Throttle login attempts by IP address
  throttle("auth/login/ip", limit: 5, period: 60.seconds) do |req|
    req.ip if req.path == "/v1/auth/sign_in" && req.post?
  end

  # Throttle login attempts by email to prevent credential stuffing
  throttle("auth/login/email", limit: 5, period: 60.seconds) do |req|
    if req.path == "/v1/auth/sign_in" && req.post?
      # Extract email from request body for per-account throttling
      req.params.dig("user", "email")&.downcase&.strip
    end
  end

  # Throttle signup attempts by IP address
  throttle("auth/signup/ip", limit: 5, period: 60.seconds) do |req|
    req.ip if req.path == "/v1/auth/sign_up" && req.post?
  end

  # Throttle password reset requests by IP address
  throttle("auth/password_reset/ip", limit: 5, period: 60.seconds) do |req|
    req.ip if req.path == "/v1/auth/password" && req.post?
  end

  # Throttle email confirmation resend by IP address
  throttle("auth/confirmation/ip", limit: 5, period: 60.seconds) do |req|
    req.ip if req.path == "/v1/auth/confirmation" && req.post?
  end

  # Throttle OAuth callback attempts by IP address
  throttle("auth/oauth/ip", limit: 5, period: 60.seconds) do |req|
    req.ip if req.path.start_with?("/v1/auth/google_oauth2")
  end

  ### Other Public Endpoints ###
  # Endpoints accessible without authentication.
  # Moderate limit: 10 requests per minute per IP.

  # Throttle contact sales form submissions
  throttle("public/contact_sales/ip", limit: 10, period: 60.seconds) do |req|
    req.ip if req.path == "/v1/contact_sales" && req.post?
  end

  # Throttle public invitation lookups
  throttle("public/invitations/ip", limit: 10, period: 60.seconds) do |req|
    req.ip if req.path.match?(%r{\A/v1/invitations/}) && req.get?
  end

  # Throttle pixel tracking endpoints (public, no auth)
  throttle("public/pixel/ip", limit: 10, period: 60.seconds) do |req|
    req.ip if req.path.match?(%r{\A/v1/pixel/})
  end

  # Throttle webhook endpoints to prevent flood attacks
  throttle("webhooks/stripe/ip", limit: 10, period: 60.seconds) do |req|
    req.ip if req.path == "/v1/webhooks/stripe" && req.post?
  end

  throttle("webhooks/enrichment/ip", limit: 10, period: 60.seconds) do |req|
    req.ip if req.path == "/v1/webhooks/enrichment" && req.post?
  end

  # Throttle Slack webhook endpoints
  throttle("webhooks/slack/ip", limit: 10, period: 60.seconds) do |req|
    req.ip if req.path.start_with?("/v1/integrations/slack/") && req.post?
  end

  ### Extension API ###
  # Chrome extension endpoints use token auth, not JWT.
  # Higher limit since extensions poll periodically.
  throttle("extension/ip", limit: 60, period: 60.seconds) do |req|
    req.ip if req.path.start_with?("/v1/extension")
  end

  ### General API ###
  # Catch-all throttle for all authenticated API requests.
  # Generous limit for normal usage, prevents runaway scripts.
  throttle("api/ip", limit: 300, period: 5.minutes) do |req|
    # Skip asset paths and PostHog proxy (has its own upstream limits)
    req.ip unless req.path.start_with?("/assets") || req.path.start_with?("/ingest")
  end

  ### Custom Throttled Response ###
  # Returns a JSON error with Retry-After header on 429 responses.
  # The Retry-After header tells clients how long to wait before retrying.
  self.throttled_responder = lambda do |env|
    match_data = env["rack.attack.match_data"] || {}
    retry_after = match_data[:period]

    headers = {
      "Content-Type" => "application/json",
      "Retry-After" => retry_after.to_s
    }

    body = {
      error: {
        code: "rate_limited",
        message: "Rate limit exceeded. Please retry after #{retry_after} seconds."
      }
    }

    [429, headers, [body.to_json]]
  end
end
