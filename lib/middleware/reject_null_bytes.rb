# frozen_string_literal: true

# Postgres cannot take a null byte in text, so one in a parameter raised
# ArgumentError (a 500), or was queued and failed later in a job. This answers
# 400 before any controller runs, whatever the parameter and whoever asks.
#
# The request is refused, not cleaned up: stripping would act on a value the
# caller did not send, and the throttles count the value they did send.
class RejectNullBytes
  # Requests whose bytes are not ours to judge: posthog-js sends the proxy
  # compressed bodies, signed webhooks are answered on the signature over their
  # raw body, and the disk service receives file contents.
  UNCHECKED_PATHS = %r{
    \A/(?: ingest/ | rails/active_storage/disk/
         | v1/(?: webhooks/(?:stripe|enrichment) | integrations/slack/(?:events|commands|interactive) ) (?=[./]|\z) )
  }x

  # The passwords Devise reads. User answers for a null byte in these, so that
  # sign-in still fails as any wrong password does (401 after one hash) and
  # sign-up and reset say what is wrong with the password.
  PASSWORDS = %w[password password_confirmation current_password].freeze

  REFUSAL = { error: { code: "BAD_REQUEST", message: "Request contains a null byte." } }.to_json.freeze

  # Whether a parameter, or anything nested in it, holds a null byte. An uploaded
  # file's contents are left alone; its name and type are text that gets stored.
  def self.null_byte?(value)
    case value
    when String then value.include?("\0")
    when Array then value.any? { |element| null_byte?(element) }
    when Hash then value.any? { |key, element| null_byte?(key) || null_byte?(element) }
    when ActionDispatch::Http::UploadedFile then null_byte?([value.original_filename, value.content_type])
    else false
    end
  end

  def initialize(app)
    @app = app
  end

  def call(env)
    return @app.call(env) if env["PATH_INFO"].b.squeeze("/").match?(UNCHECKED_PATHS) || !null_byte_in_request?(env)

    Rails.logger.info("[RejectNullBytes] Refused #{env["REQUEST_METHOD"]} #{env["PATH_INFO"]}")
    [400, { "content-type" => "application/json; charset=utf-8" }, [REFUSAL]]
  end

  private

  def null_byte_in_request?(env)
    # The router decodes path parameters, and %00 is how a path carries the byte.
    return true if env["PATH_INFO"].include?("%00")

    request = ActionDispatch::Request.new(env)
    [request.query_parameters, request.request_parameters].any? do |params|
      self.class.null_byte?(without_passwords(params))
    end
  rescue ActionDispatch::Http::Parameters::ParseError, ActionController::BadRequest
    false # Rails refuses these itself when the controller reads them.
  end

  def without_passwords(params)
    user = params["user"]
    return params unless user.is_a?(Hash)

    params.merge("user" => user.reject { |key, value| PASSWORDS.include?(key) && value.is_a?(String) })
  end
end
