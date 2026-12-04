class Rack::Attack
  # The visitor's address. In production req.ip is not it: Fly Proxy ends
  # X-Forwarded-For with the app's own public address, which every visitor
  # shares, and puts the visitor's in Fly-Client-IP.
  def self.client_ip(req)
    req.get_header("HTTP_FLY_CLIENT_IP").presence || req.ip
  end

  # A POST the router would send to this path. Rack::Attack has already squeezed
  # repeated slashes and dropped a trailing one, but the router also accepts any
  # format suffix (/v1/auth/sign_in.json), so never compare paths with ==.
  def self.post_to?(req, path)
    req.post? && req.path.match?(%r{\A#{Regexp.escape(path)}(\.[^/]*)?\z})
  end

  # The email an auth request names, read the way Devise will read it: from a
  # JSON or form body, or the query string. Rack's req.params never sees JSON.
  def self.submitted_email(req)
    request = ActionDispatch::Request.new(req.env)
    user = request.request_parameters.merge(request.query_parameters)["user"]
    email = user["email"] if user.is_a?(Hash)
    email.downcase.strip.presence if email.is_a?(String)
  rescue ActionDispatch::Http::Parameters::ParseError, ActionController::BadRequest
    nil # Rails rejects the request itself.
  end

  # Throttle Rules

  # Limit all requests by visitor (300 requests per 5 minutes). The PostHog
  # proxy is left out: posthog-js sends events and session recordings often
  # enough to use up the allowance the app itself needs.
  throttle("req/ip", limit: 300, period: 5.minutes) do |req|
    client_ip(req) unless req.path.start_with?("/ingest/")
  end

  # Limit login attempts by visitor (5 per 20 seconds)
  throttle("logins/ip", limit: 5, period: 20.seconds) do |req|
    client_ip(req) if post_to?(req, "/v1/auth/sign_in")
  end

  # Limit login attempts by email (5 per minute)
  throttle("logins/email", limit: 5, period: 60.seconds) do |req|
    submitted_email(req) if post_to?(req, "/v1/auth/sign_in")
  end

  # Limit signup attempts by visitor (3 per hour)
  throttle("signups/ip", limit: 3, period: 1.hour) do |req|
    client_ip(req) if post_to?(req, "/v1/auth/sign_up")
  end

  # Limit password reset requests by visitor (5 per hour)
  throttle("passwords/ip", limit: 5, period: 1.hour) do |req|
    client_ip(req) if post_to?(req, "/v1/auth/password")
  end

  # Limit password reset requests by email (3 per hour), registered or not. Each
  # can put another message in that inbox.
  throttle("passwords/email", limit: 3, period: 1.hour) do |req|
    submitted_email(req) if post_to?(req, "/v1/auth/password")
  end

  # Limit confirmation resends by visitor (5 per hour)
  throttle("confirmations/ip", limit: 5, period: 1.hour) do |req|
    client_ip(req) if post_to?(req, "/v1/auth/confirmation")
  end

  # Limit confirmation resends by email (3 per hour), registered or not. Each
  # can put another message in that inbox.
  throttle("confirmations/email", limit: 3, period: 1.hour) do |req|
    submitted_email(req) if post_to?(req, "/v1/auth/confirmation")
  end

  # Limit contact sales inquiries (5 per hour per visitor). The endpoint is
  # public and each request emails the admin inbox.
  throttle("contact_sales/ip", limit: 5, period: 1.hour) do |req|
    client_ip(req) if post_to?(req, "/v1/contact_sales")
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
