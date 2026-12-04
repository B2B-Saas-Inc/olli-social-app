# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class SlackCommandsController < ApplicationController
        skip_before_action :authenticate_user!
        before_action :verify_slack_signature
        before_action :refuse_null_byte

        # POST /api/v1/integrations/slack/commands
        def create
          command = params[:command]
          text = params[:text]
          team_id = params[:team_id]
          user_id = params[:user_id]
          channel_id = params[:channel_id]
          response_url = params[:response_url]
          trigger_id = params[:trigger_id]

          result = ::Slack::CommandService.new.handle(
            command: command,
            text: text,
            team_id: team_id,
            user_id: user_id,
            channel_id: channel_id,
            response_url: response_url,
            trigger_id: trigger_id
          )

          render json: result, status: :ok
        end

        private

        # RejectNullBytes leaves signed Slack requests to their controllers. A
        # draft cannot be saved with the byte, and the command parser's strip
        # would remove one at the end and save what is left.
        def refuse_null_byte
          return unless RejectNullBytes.null_byte?(params.to_unsafe_h)

          Rails.logger.warn("[SlackCommands] Refused: null byte in a parameter")
          render_bad_request("Request contains a null byte.")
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
