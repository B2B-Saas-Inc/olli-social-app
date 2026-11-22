Rails.application.config.middleware.insert_before 0, Rack::Cors do
  # Cross-origin pixel tracking (sendBeacon POST triggers CORS preflight)
  allow do
    origins(/.*/)
    resource "/v1/pixel/*",
             headers: :any,
             methods: %i[get post options],
             credentials: false,
             max_age: 3600
  end

  # Main app CORS
  allow do
    origins(
      ENV.fetch("FRONTEND_URL", "http://localhost:3001"),
      "https://app.ollisocial.com",
      "https://ollisocial.com"
    )

    resource "*",
             headers: :any,
             methods: %i[get post put patch delete options head],
             expose: %w[Authorization X-Total-Count X-Total-Pages X-Page X-Per-Page],
             credentials: true,
             max_age: 86_400
  end
end
