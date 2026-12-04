Devise.setup do |config|
  config.secret_key = ENV.fetch("DEVISE_SECRET_KEY") { Rails.application.credentials.devise_secret_key }

  config.mailer_sender = "noreply@ollisocial.com"
  config.mailer = "AuthMailer"

  require "devise/orm/active_record"

  config.case_insensitive_keys = [:email]
  config.strip_whitespace_keys = [:email]

  # No sign-in is written to the session. Revoking or expiring a token does not
  # reach a cookie. User.serialize_from_session refuses cookies issued before.
  config.skip_session_storage = %i[http_auth params_auth]

  config.stretches = Rails.env.test? ? 1 : 12

  # Hash the submitted password even when no account has the email, so that a
  # failed sign-in takes as long either way and does not say who is registered.
  config.paranoid = true

  config.reconfirmable = true

  config.password_length = 8..128
  config.email_regexp = /\A[^@\s]+@[^@\s]+\z/

  config.reset_password_within = 6.hours

  config.sign_out_via = :delete

  config.responder.error_status = :unprocessable_entity
  config.responder.redirect_status = :see_other

  # API-only: never redirect on auth failure; always return 401
  config.navigational_formats = []

  # JWT Configuration
  config.jwt do |jwt|
    jwt.secret = ENV.fetch("DEVISE_JWT_SECRET_KEY") { Rails.application.credentials.devise_jwt_secret_key }
    jwt.dispatch_requests = [
      ["POST", %r{^/v1/auth/sign_in$}]
    ]
    jwt.revocation_requests = [
      ["DELETE", %r{^/v1/auth/sign_out$}]
    ]
    jwt.expiration_time = 24.hours.to_i
  end

  # OmniAuth
  config.omniauth :google_oauth2,
                  ENV.fetch("GOOGLE_CLIENT_ID", nil),
                  ENV.fetch("GOOGLE_CLIENT_SECRET", nil),
                  {
                    scope: "email,profile",
                    prompt: "select_account",
                    access_type: "offline",
                    path_prefix: "/v1/auth",
                    provider_ignores_state: true
                  }
end
