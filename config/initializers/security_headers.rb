# frozen_string_literal: true

# Security headers applied to every response.
#
# - X-Content-Type-Options: nosniff
#     Prevents browsers from MIME-sniffing the Content-Type, mitigating
#     drive-by download attacks.
#
# - X-Frame-Options: DENY
#     Prevents the app from being embedded in iframes on any domain,
#     blocking clickjacking attacks.
#
# - Referrer-Policy: strict-origin-when-cross-origin
#     Sends the full URL as referrer for same-origin requests but only
#     the origin for cross-origin requests, limiting information leakage.
#
# - X-Download-Options: noopen
#     Prevents IE from executing downloads in the site's context.
#
# - X-Permitted-Cross-Domain-Policies: none
#     Prevents Adobe Flash/Acrobat from loading content cross-domain.
#
# - Permissions-Policy
#     Disables browser features that this API backend does not use
#     (camera, microphone, geolocation, etc.).
#
# Addresses LOW-6 from the adversarial audit.
Rails.application.config.action_dispatch.default_headers = {
  "X-Content-Type-Options" => "nosniff",
  "X-Frame-Options"        => "DENY",
  "Referrer-Policy"        => "strict-origin-when-cross-origin",
  "X-Download-Options"     => "noopen",
  "X-Permitted-Cross-Domain-Policies" => "none",
  "Permissions-Policy"     => "camera=(), microphone=(), geolocation=(), payment=()"
}
