class Rack::Attack
  # The visitor's address. In production req.ip is not it: Fly Proxy ends
  # X-Forwarded-For with the app's own public address, which every visitor
  # shares, and puts the visitor's in Fly-Client-IP.
  def self.client_ip(req)
    req.get_header("HTTP_FLY_CLIENT_IP").presence || req.ip
  end

  # Throttle Rules

  # Limit all requests by IP (300 requests per 5 minutes)
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    req.ip unless req.path.start_with?("/assets") || req.path.start_with?("/ingest")
  end

  # Limit login attempts by IP (5 per 20 seconds)
  throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
    req.ip if req.path == "/v1/auth/sign_in" && req.post?
  end

  # Limit login attempts by email (5 per minute)
  throttle("logins/email", limit: 5, period: 60.seconds) do |req|
    req.params.dig("user", "email")&.downcase&.strip if req.path == "/v1/auth/sign_in" && req.post?
  end

  # Limit signup attempts by IP (3 per hour)
  throttle("signups/ip", limit: 3, period: 1.hour) do |req|
    req.ip if req.path == "/v1/auth/sign_up" && req.post?
  end

  # Limit password reset requests (5 per hour)
  throttle("passwords/ip", limit: 5, period: 1.hour) do |req|
    req.ip if req.path == "/v1/auth/password" && req.post?
  end

  # Limit contact sales inquiries (5 per hour per visitor). The endpoint is
  # public and each request emails the admin inbox. The router also accepts a
  # format suffix (/v1/contact_sales.json), so count that too.
  throttle("contact_sales/ip", limit: 5, period: 1.hour) do |req|
    client_ip(req) if req.post? && req.path.match?(%r{\A/v1/contact_sales(\.[^/]*)?\z})
  end

  # Custom Responses
  self.throttled_responder = lambda do |request|
    retry_after = (request.env["rack.attack.match_data"] || {})[:period]
    [
      429,
      {
        "content-type" => "application/json",
        "retry-after" => retry_after.to_s
      },
      [{ error: { code: "rate_limited", message: "Rate limit exceeded. Retry after #{retry_after} seconds." } }.to_json]
    ]
  end
end
