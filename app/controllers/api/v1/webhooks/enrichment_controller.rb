# frozen_string_literal: true

module Api
  module V1
    module Webhooks
      class EnrichmentController < ApplicationController
        skip_before_action :authenticate_user!

        # POST /api/v1/webhooks/enrichment
        def receive
          payload = request.body.read
          signature = request.headers["X-Webhook-Signature"]
          secret = ENV.fetch("ENRICHMENT_WEBHOOK_SECRET", nil)

          unless secret.present? && valid_signature?(payload, signature, secret)
            render json: { error: { code: "unauthorized", message: "Invalid signature" } }, status: :unauthorized
            return
          end

          data = JSON.parse(payload)
          provider = detect_provider(request.headers, data)

          EnrichmentWebhookJob.perform_later(
            payload: data,
            provider: provider
          )

          head :ok
        rescue JSON::ParserError
          render json: { error: { code: "bad_request", message: "Invalid JSON payload" } }, status: :bad_request
        end

        private

        def valid_signature?(payload, signature, secret)
          return false if signature.blank?

          expected = OpenSSL::HMAC.hexdigest("SHA256", secret, payload)
          ActiveSupport::SecurityUtils.secure_compare(expected, signature)
        end

        def detect_provider(headers, data)
          return "vector" if headers["X-Vector-Webhook"].present? || data.key?("vector_id")

          "unknown"
        end
      end
    end
  end
end
