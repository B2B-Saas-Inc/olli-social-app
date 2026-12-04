# frozen_string_literal: true

# Headers on every response, on top of the Rails defaults. This is an API: no
# page of it belongs in a frame or needs a browser feature.
Rails.application.config.action_dispatch.default_headers.merge!(
  "x-frame-options" => "DENY",
  "x-content-type-options" => "nosniff",
  "referrer-policy" => "strict-origin-when-cross-origin",
  "x-download-options" => "noopen",
  "x-permitted-cross-domain-policies" => "none",
  "permissions-policy" => "camera=(), microphone=(), geolocation=(), payment=()"
)
