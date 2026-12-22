class Rack::Attack
  # The visitor's address. In production req.ip is not it: Fly Proxy ends
  # X-Forwarded-For with the app's own public address, which every visitor
  # shares, and puts the visitor's in Fly-Client-IP.
  def self.client_ip(req)
    req.get_header("HTTP_FLY_CLIENT_IP").presence || req.ip
  end

  # A request the router would send to this path. Rack::Attack has already
  # squeezed repeated slashes and dropped a trailing one, but the router also
  # accepts any format suffix (/v1/auth/sign_in.json), so never compare paths
  # with ==.
  def self.routed_to?(req, path)
    req.path.match?(%r{\A#{Regexp.escape(path)}(\.[^/]*)?\z})
  end

  def self.post_to?(req, path)
    req.post? && routed_to?(req, path)
  end

  # A request for an invitation by its token.
  def self.invitation_lookup?(req)
    (req.get? || req.head?) && req.path.start_with?("/v1/invitations/")
  end

  # A request on a short-link host (ShortLinkRedirectsController).
  def self.short_link?(req)
    ShortLinks::Hosts.serves?(req.host) || BioPages::Config.serves?(req.host)
  end

  def self.account_deletion?(req)
    req.delete? && routed_to?(req, "/v1/profile")
  end

  # The person a request is signed in as: the user id in a valid session
  # token, so a new sign-in does not reset a per-person limit. Other tokens
  # (API keys, extension tokens) fall back to their digest.
  def self.signed_in_person(req)
    token = req.get_header("HTTP_AUTHORIZATION").to_s.split.last
    return unless token

    Warden::JWTAuth::TokenDecoder.new.call(token)["sub"].presence || session_token_digest(req)
  rescue JWT::DecodeError
    session_token_digest(req)
  end

  # A digest of the session token a request carries, so a throttle can follow
  # one token across addresses without keeping it in the cache.
  def self.session_token_digest(req)
    token = req.get_header("HTTP_AUTHORIZATION").to_s.split.last
    Digest::SHA256.hexdigest(token) if token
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
    client_ip(req) unless req.path.start_with?("/ingest/") || short_link?(req)
  end

  # Clicks on short links: busier than the app (a whole office can share one
  # address), and the limit also slows anyone guessing codes.
  throttle("short_links/ip", limit: 300, period: 1.minute) do |req|
    client_ip(req) if short_link?(req)
  end

  # Reports about a Link in bio page, which anyone can send.
  throttle("bio_reports/ip", limit: 5, period: 1.hour) do |req|
    client_ip(req) if req.post? && short_link?(req) && req.path.end_with?("/report")
  end

  # Someone leaving their email on a page: a shared office or phone network is
  # one address, so this is generous, and still stops a script filling a list.
  throttle("bio_signups/ip", limit: 20, period: 1.hour) do |req|
    client_ip(req) if req.post? && short_link?(req) && req.path.end_with?("/subscribe")
  end

  # Checking whether a handle is free, so nobody can list every handle.
  throttle("bio_handles/ip", limit: 60, period: 1.minute) do |req|
    client_ip(req) if req.get? && req.path.end_with?("/bio_page/handle_check")
  end

  # Automation webhooks: 60 a minute per automation (spec 7.3), whoever sends.
  throttle("automation_hooks/token", limit: 60, period: 1.minute) do |req|
    req.path.delete_prefix("/v1/hooks/in/") if req.post? && req.path.start_with?("/v1/hooks/in/")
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

  # Limit account deletion attempts by visitor and by session token (5 per hour
  # each). Each one tries a password.
  throttle("account_deletion/ip", limit: 5, period: 1.hour) do |req|
    client_ip(req) if account_deletion?(req)
  end

  throttle("account_deletion/token", limit: 5, period: 1.hour) do |req|
    session_token_digest(req) if account_deletion?(req)
  end

  # Feed link previews (30 a minute per person, spec 12.1): each one makes the
  # server fetch a page, so nobody may turn it into a crawler.
  throttle("feed_previews/person", limit: 30, period: 1.minute) do |req|
    signed_in_person(req) if req.post? && req.path.match?(%r{\A/v1/workspaces/[^/]+/feed_items/preview(\.[^/]*)?\z})
  end

  # Extension clips (30 a minute per token, spec 14.2): each one makes the
  # server fetch a page and a picture, like a Feed preview.
  throttle("extension_clips/token", limit: 30, period: 1.minute) do |req|
    token = req.get_header("HTTP_X_OLLI_EXTENSION_TOKEN").to_s
    Digest::SHA256.hexdigest(token) if token.present? && post_to?(req, "/v1/extension/clips")
  end

  # Reddit posts added from the extension (30 a minute per token): each one can
  # fetch a picture and notify the workspace.
  throttle("extension_reddit_posts/token", limit: 30, period: 1.minute) do |req|
    token = req.get_header("HTTP_X_OLLI_EXTENSION_TOKEN").to_s
    Digest::SHA256.hexdigest(token) if token.present? && post_to?(req, "/v1/extension/reddit_posts")
  end

  # Agent sign-in (see AgentOAuth). Registration is open to anyone and each one
  # writes a row; token requests guess at codes and refresh tokens.
  throttle("agent_oauth_register/ip", limit: 20, period: 1.hour) do |req|
    client_ip(req) if post_to?(req, "/oauth/register")
  end
  throttle("agent_oauth_token/ip", limit: 120, period: 1.minute) do |req|
    client_ip(req) if post_to?(req, "/oauth/token") || post_to?(req, "/oauth/revoke")
  end

  # Limit invitation lookups (10 a minute per visitor). They need no sign-in and
  # answer to whoever holds a token.
  throttle("invitations/ip", limit: 10, period: 1.minute) do |req|
    client_ip(req) if invitation_lookup?(req)
  end

  # Shared post previews (60 a minute per visitor): they need no sign-in and
  # answer to whoever holds a token, and a first view may read a link's page.
  throttle("post_previews/ip", limit: 60, period: 1.minute) do |req|
    client_ip(req) if req.get? && req.path.start_with?("/v1/public/post_previews/")
  end

  # Limit Google sign-in callbacks (5 a minute per visitor)
  throttle("google_callback/ip", limit: 5, period: 1.minute) do |req|
    client_ip(req) if routed_to?(req, "/v1/auth/google_oauth2/callback")
  end

  # Studio's AI calls (reading a screenshot, designing from a description,
  # writing copy) and Figma imports: 30 per 10 minutes per session. The plan's
  # monthly allowance caps the AI ones.
  throttle("studio_ai/token", limit: 30, period: 10.minutes) do |req|
    next unless req.post? && req.path.match?(%r{/studio/templates(?:/generate|/figma|/[^/]+/(?:retry|suggest_copy))?\z})

    session_token_digest(req)
  end

  # Studio fetches an RSS item's picture from the feed's server the first time
  # it is drawn: 120 per 10 minutes per session.
  throttle("studio_feed_image/token", limit: 120, period: 10.minutes) do |req|
    next unless req.get? && req.path.match?(%r{/studio/feed_items/[^/]+/image\z})

    session_token_digest(req)
  end

  # One-click amplification sends on the member's own accounts: 30 actions per
  # 10 minutes per session, under every network's own per-person limit. AI
  # comment suggestions: 20 per 10 minutes.
  throttle("amplification_actions/token", limit: 30, period: 10.minutes) do |req|
    next unless req.post? && req.path.match?(%r{/amplification_posts/[^/]+/actions(?:/self_report)?\z})

    session_token_digest(req)
  end

  throttle("amplification_suggest/token", limit: 20, period: 10.minutes) do |req|
    next unless req.post? && req.path.match?(%r{/amplification_posts/[^/]+/actions/suggest_comment\z})

    session_token_digest(req)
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
