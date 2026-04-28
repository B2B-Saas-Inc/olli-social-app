# frozen_string_literal: true

# Concern: SlackVerifiable
# Provides Slack request signature verification as a before_action.
# Replaces the duplicated verify_slack_signature methods previously
# copy-pasted across SlackEventsController, SlackCommandsController,
# and SlackInteractiveController.
#
# Security fix: The original implementation rendered a 401 response on
# invalid signatures but did NOT halt the action chain (missing `return`
# after render), allowing the controller action to proceed and causing
# a DoubleRenderError (500). This concern uses `performed?` checks and
# explicit `return` statements to ensure the action chain halts immediately
# when signature verification fails.
module SlackVerifiable
  extend ActiveSupport::Concern

  included do
    # Run signature verification before every action in the including controller.
    # This replaces the previous before_action declarations in each controller.
    before_action :verify_slack_signature
  end

  private

  # Verifies the Slack request signature using HMAC-SHA256.
  # Returns 401 Unauthorized and halts the request if:
  #   - Required headers are missing
  #   - The timestamp is older than 5 minutes (replay protection)
  #   - The computed signature does not match the provided signature
  def verify_slack_signature
    timestamp = request.headers["X-Slack-Request-Timestamp"]
    signature = request.headers["X-Slack-Signature"]

    # Reject requests missing required Slack signature headers
    if timestamp.blank? || signature.blank?
      head :unauthorized
      return
    end

    # Protect against replay attacks: reject requests older than 5 minutes
    if (Time.current.to_i - timestamp.to_i).abs > 300
      head :unauthorized
      return
    end

    # Read and rewind the request body for signature computation
    request.body.rewind
    body = request.body.read
    request.body.rewind

    # Compute the expected HMAC-SHA256 signature
    sig_basestring = "v0:#{timestamp}:#{body}"
    signing_secret = ENV.fetch("SLACK_SIGNING_SECRET")
    computed_signature = "v0=#{OpenSSL::HMAC.hexdigest('SHA256', signing_secret, sig_basestring)}"

    # Use constant-time comparison to prevent timing attacks
    unless ActiveSupport::SecurityUtils.secure_compare(computed_signature, signature)
      head :unauthorized
      return
    end
  end
end
