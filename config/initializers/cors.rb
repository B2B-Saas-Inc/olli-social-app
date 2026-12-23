# The origins the web app is served from. The staging site has no API of its own:
# it is the staging branch's web app on this API, with real data.
app_origins = [
  ENV.fetch("FRONTEND_URL", "http://localhost:3001"),
  "https://app.ollisocial.com",
  "https://staging.ollisocial.com",
  "https://ollisocial.com"
].uniq

# Action Cable checks a WebSocket's Origin against its own list, not CORS, and
# on its own allows only the API's own host. Development keeps the Rails default
# of any localhost port.
Rails.application.config.action_cable.allowed_request_origins = app_origins unless Rails.env.development?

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
    origins(*app_origins)

    resource "*",
             headers: :any,
             methods: %i[get post put patch delete options head],
             expose: %w[Authorization X-Total-Count X-Total-Pages X-Page X-Per-Page],
             credentials: true,
             max_age: 86_400
  end
end
