# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class SlackInteractiveController < ApplicationController
        skip_before_action :authenticate_user!
        before_action :verify_slack_signature

        # POST /api/v1/integrations/slack/interactive
        def create
          # Slack sends interactive payloads as form-encoded with a "payload" field
          payload = JSON.parse(params[:payload])

          result = ::Slack::InteractiveService.new.handle(payload)

          render json: result, status: :ok
        end

        private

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
