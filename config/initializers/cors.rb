# frozen_string_literal: true

# CORS configuration for the olli-social-app API.
#
# Two CORS policies are defined:
#   1. Pixel/tracking endpoints -- restricted to an explicit origin allowlist
#      loaded from the PIXEL_ALLOWED_ORIGINS env var (comma-separated). Falls
#      back to the main FRONTEND_URL when the variable is not set.
#   2. Main API endpoints -- restricted to the known frontend origins.
#
# This replaces the previous wildcard (.*) policy on pixel routes, which
# allowed any origin to call PII-accepting endpoints like /v1/pixel/:id/identify.
# See: MEDIUM-1 in the adversarial audit report.

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  # ── Pixel / tracking endpoints ──
  # These endpoints are called cross-origin from customer websites where
  # the tracking pixel is embedded. We restrict origins to an explicit
  # allowlist so that only authorised sites can call PII-accepting endpoints
  # (e.g. /identify which receives email, company, linkedin_url).
  pixel_origins = ENV.fetch("PIXEL_ALLOWED_ORIGINS", "").split(",").map(&:strip).reject(&:blank?)

  # Always include the main frontend URL as a permitted pixel origin.
  frontend_url = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
  pixel_origins << frontend_url unless pixel_origins.include?(frontend_url)

  allow do
    origins(*pixel_origins)
    resource "/v1/pixel/*",
      headers: :any,
      methods: [:get, :post, :options],
      credentials: false,
      max_age: 3600
  end

  # ── Main app CORS ──
  allow do
    origins(
      frontend_url,
      "https://app.olli.social",
      "https://olli.social"
    )

    resource "*",
      headers: :any,
      methods: [:get, :post, :put, :patch, :delete, :options, :head],
      expose: ["Authorization", "X-Total-Count", "X-Total-Pages", "X-Page", "X-Per-Page"],
      credentials: true,
      max_age: 86400
  end
end
