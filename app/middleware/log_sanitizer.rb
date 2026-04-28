# frozen_string_literal: true

# Rack middleware that redacts known sensitive values from request
# and response logging. Works alongside Rails' built-in
# filter_parameters (which only covers params) by sanitizing
# headers and other request metadata that may appear in logs.
#
# Sensitive headers are replaced with "[FILTERED]" before the
# request is passed to the Rails logger. This prevents API keys,
# bearer tokens, and other credentials from appearing in log files,
# log aggregation services, or error tracking tools.
#
# Addresses LOW-8 from the adversarial audit.
class LogSanitizer
  # Headers whose values must never appear in logs.
  # Matched case-insensitively against both raw header names and
  # Rails' HTTP_* normalized names.
  SENSITIVE_HEADERS = %w[
    Authorization
    X-API-Key
    X-Olli-Extension-Token
    Cookie
    Set-Cookie
  ].freeze

  # Rack-normalized versions of the sensitive headers for efficient
  # lookup during request processing.
  SENSITIVE_RACK_KEYS = SENSITIVE_HEADERS.map { |h|
    "HTTP_#{h.upcase.tr('-', '_')}"
  }.to_set.freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    # Redact sensitive headers in the Rack environment so downstream
    # middleware and loggers never see the raw values.
    sanitize_request_headers(env)

    status, headers, response = @app.call(env)

    # Redact sensitive response headers before they reach the logger.
    sanitize_response_headers(headers)

    [status, headers, response]
  end

  private

  # Replace sensitive header values in the Rack env hash with a
  # "[FILTERED]" placeholder. The original values are preserved in
  # a private key so the application can still access them for
  # authentication, but loggers will only see the redacted version.
  def sanitize_request_headers(env)
    SENSITIVE_RACK_KEYS.each do |key|
      next unless env.key?(key)

      # Preserve the original value for authentication middleware.
      env["olli.original_#{key}"] = env[key]
      env[key] = "[FILTERED]"
    end

    # Also handle the non-prefixed Authorization header that some
    # middleware reads directly.
    if env.key?("HTTP_AUTHORIZATION")
      env["olli.original_HTTP_AUTHORIZATION"] ||= env["HTTP_AUTHORIZATION"]
      env["HTTP_AUTHORIZATION"] = "[FILTERED]"
    end
  end

  # Redact sensitive values in outbound response headers.
  def sanitize_response_headers(headers)
    SENSITIVE_HEADERS.each do |name|
      headers[name] = "[FILTERED]" if headers.key?(name)
    end
  end
end
