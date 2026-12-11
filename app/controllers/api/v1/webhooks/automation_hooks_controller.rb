# frozen_string_literal: true

module Api
  module V1
    module Webhooks
      # Webhook triggers for automations (spec 7.3). Each automation has its own
      # address and signing secret. Requests are JSON, signed with
      # X-Olli-Signature: t=<unix>,v1=<hex HMAC-SHA256 of "t.body">. Rate limited
      # to 60 a minute per address in Rack::Attack.
      class AutomationHooksController < ApplicationController
        skip_before_action :authenticate_user!

        TOLERANCE = 5.minutes
        MAX_BODY = 256.kilobytes

        # POST /v1/hooks/in/:token
        def receive
          body = request.body.read(MAX_BODY + 1).to_s
          return refuse(:payload_too_large, "payload_too_large", "The body is larger than 256 KB.") if body.bytesize > MAX_BODY

          automation = Automation.find_by(webhook_token: params[:token].to_s) if params[:token].present?
          return unauthorized unless automation && signed?(automation, body)

          payload = parse(body)
          return refuse(:bad_request, "bad_request", "The body must be a JSON object.") unless payload
          return refuse(:conflict, "automation_off", "This automation is turned off.") unless live?(automation)

          title = payload[automation.field_for("title")]
          return refuse(:unprocessable_content, "missing_title", "The body has no #{automation.field_for("title")}.") if title.blank?

          run, created = ::Automations::Trigger.new(automation).webhook!(payload, idempotency_key: request.headers["Idempotency-Key"])
          render json: { data: { run_id: run.id, status: run.status, repeat: !created } }, status: :accepted
        end

        private

        def signed?(automation, body)
          secret = automation.webhook_secret
          parts = request.headers["X-Olli-Signature"].to_s.split(",").to_h { |part| part.strip.split("=", 2) }
          stamp = parts["t"].to_s
          given = parts["v1"].to_s
          return false if secret.blank? || !stamp.match?(/\A\d+\z/) || given.empty?
          return false if (Time.current.to_i - stamp.to_i).abs > TOLERANCE

          expected = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{stamp}.#{body}")
          ActiveSupport::SecurityUtils.secure_compare(expected, given)
        end

        def live?(automation)
          automation.enabled &&
            FeatureFlagService.flags_for(workspace: automation.workspace, user: automation.created_by)["automations"] == true
        end

        def parse(body)
          data = JSON.parse(body)
          data.is_a?(Hash) ? data : nil
        rescue JSON::ParserError
          nil
        end

        def unauthorized
          refuse(:unauthorized, "unauthorized", "The signature is missing, wrong or more than 5 minutes old.")
        end

        def refuse(status, code, message)
          render json: { error: { code: code, message: message } }, status: status
        end
      end
    end
  end
end
