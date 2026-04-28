# frozen_string_literal: true

# Rack::Attack configuration for rate limiting and request throttling.
# Protects authentication endpoints and extension APIs from brute-force attacks.
class Rack::Attack
  # --------------------------------------------------------------------------
  # General rate limiting
  # --------------------------------------------------------------------------

  # Limit all requests by IP (300 requests per 5 minutes).
  # Excludes static assets and PostHog ingestion proxy paths.
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    req.ip unless req.path.start_with?("/assets") || req.path.start_with?("/ingest")
  end

  # --------------------------------------------------------------------------
  # Authentication rate limiting
  # --------------------------------------------------------------------------

  # Limit login attempts by IP (5 per 20 seconds).
  # Prevents credential stuffing and brute-force password attacks.
  throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
    if req.path == "/v1/auth/sign_in" && req.post?
      req.ip
    end
  end

  # Limit login attempts by email (5 per minute).
  # Prevents targeted brute-force attacks against specific accounts.
  throttle("logins/email", limit: 5, period: 60.seconds) do |req|
    if req.path == "/v1/auth/sign_in" && req.post?
      req.params.dig("user", "email")&.downcase&.strip
    end
  end

  # Limit signup attempts by IP (3 per hour).
  # Prevents automated account creation / spam registrations.
  throttle("signups/ip", limit: 3, period: 1.hour) do |req|
    if req.path == "/v1/auth/sign_up" && req.post?
      req.ip
    end
  end

  # Limit password reset requests (5 per hour).
  # Prevents email flooding via password reset endpoint.
  throttle("passwords/ip", limit: 5, period: 1.hour) do |req|
    if req.path == "/v1/auth/password" && req.post?
      req.ip
    end
  end

  # --------------------------------------------------------------------------
  # Extension API rate limiting
  # --------------------------------------------------------------------------

  # Limit extension authentication attempts by IP (5 per minute).
  # Prevents brute-force guessing of extension tokens.
  # This is critical because extension tokens are UUIDs and an attacker
  # could attempt to enumerate valid tokens without this limit.
  throttle("extension_auth/ip", limit: 5, period: 1.minute) do |req|
    if req.path.start_with?("/api/v1/extension") || req.path.start_with?("/v1/extension")
      req.ip
    end
  end

  # Limit extension requests by token value (5 per minute for failed attempts).
  # This rate limits per-token to prevent an attacker from rotating IPs
  # to bypass the per-IP limit while targeting specific token values.
  throttle("extension_auth/token", limit: 5, period: 1.minute) do |req|
    if req.path.start_with?("/api/v1/extension") || req.path.start_with?("/v1/extension")
      # Use the token value as the discriminator so each token gets its own bucket
      req.env["HTTP_X_OLLI_EXTENSION_TOKEN"].presence ||
        req.params["extension_token"].presence
    end
  end

  # --------------------------------------------------------------------------
  # Custom response for rate-limited requests
  # --------------------------------------------------------------------------

  # Return a JSON 429 response with Retry-After header when rate limited.
  self.throttled_responder = lambda do |env|
    retry_after = (env["rack.attack.match_data"] || {})[:period]
    [
      429,
      {
        "Content-Type" => "application/json",
        "Retry-After" => retry_after.to_s
      },
      [{ error: { code: "rate_limited", message: "Rate limit exceeded. Retry after #{retry_after} seconds." } }.to_json]
    ]
  end
end
