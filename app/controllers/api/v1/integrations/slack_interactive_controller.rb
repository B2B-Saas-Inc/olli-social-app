# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class SlackInteractiveController < ApplicationController
        skip_before_action :authenticate_user!
        before_action :verify_slack_signature

        # POST /api/v1/integrations/slack/interactive
        def create
          payload = parsed_payload
          return render_bad_request("payload must be a JSON object.") unless payload

          # RejectNullBytes leaves signed Slack requests to their controllers,
          # and a draft cannot be saved with the byte.
          if RejectNullBytes.null_byte?(payload)
            Rails.logger.warn("[SlackInteractive] Refused: null byte in the payload")
            return render_bad_request("Request contains a null byte.")
          end

          result = ::Slack::InteractiveService.new.handle(payload)

          render json: result, status: :ok
        end

        private

        # Slack sends interactive payloads form-encoded, as JSON in a "payload"
        # field. Nil when that field is missing or holds anything but an object.
        def parsed_payload
          raw = params[:payload]
          return unless raw.is_a?(String)

          data = JSON.parse(raw)
          data if data.is_a?(Hash)
        rescue JSON::ParserError
          nil
        end

        def verify_slack_signature
          timestamp = request.headers["X-Slack-Request-Timestamp"]
          signature = request.headers["X-Slack-Signature"]

          if timestamp.blank? || signature.blank?
            render json: { error: { code: "unauthorized", message: "Missing Slack signature headers" } }, status: :unauthorized
            return
          end

          if (Time.current.to_i - timestamp.to_i).abs > 300
            render json: { error: { code: "unauthorized", message: "Request timestamp too old" } }, status: :unauthorized
            return
          end

          request.body.rewind
          body = request.body.read
          request.body.rewind

          sig_basestring = "v0:#{timestamp}:#{body}"
          signing_secret = ENV.fetch("SLACK_SIGNING_SECRET")
          computed_signature = "v0=#{OpenSSL::HMAC.hexdigest("SHA256", signing_secret, sig_basestring)}"

          return if ActiveSupport::SecurityUtils.secure_compare(computed_signature, signature)

          render json: { error: { code: "unauthorized", message: "Invalid Slack signature" } }, status: :unauthorized
        end
      end
    end
  end
end
