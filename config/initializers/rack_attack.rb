# frozen_string_literal: true

class Rack::Attack
  # Throttle Rules

  # Limit all requests by IP (300 requests per 5 minutes)
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    req.ip unless req.path.start_with?("/assets") || req.path.start_with?("/ingest")
  end

  # Limit login attempts by IP (5 per 20 seconds)
  throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
    if req.path == "/v1/auth/sign_in" && req.post?
      req.ip
    end
  end

  # Limit login attempts by email (5 per minute)
  throttle("logins/email", limit: 5, period: 60.seconds) do |req|
    if req.path == "/v1/auth/sign_in" && req.post?
      req.params.dig("user", "email")&.downcase&.strip
    end
  end

  # Limit signup attempts by IP (3 per hour)
  throttle("signups/ip", limit: 3, period: 1.hour) do |req|
    if req.path == "/v1/auth/sign_up" && req.post?
      req.ip
    end
  end

  # Limit password reset requests (5 per hour)
  throttle("passwords/ip", limit: 5, period: 1.hour) do |req|
    if req.path == "/v1/auth/password" && req.post?
      req.ip
    end
  end

  # Custom Responses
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
