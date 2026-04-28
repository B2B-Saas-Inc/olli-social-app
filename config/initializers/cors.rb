# frozen_string_literal: true

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  # Cross-origin pixel tracking (sendBeacon POST triggers CORS preflight)
  allow do
    origins /.*/
    resource "/v1/pixel/*",
      headers: :any,
      methods: [:get, :post, :options],
      credentials: false,
      max_age: 3600
  end

  # Main app CORS
  allow do
    origins(
      ENV.fetch("FRONTEND_URL", "http://localhost:3001"),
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

