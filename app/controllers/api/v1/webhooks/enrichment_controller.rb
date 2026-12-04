# frozen_string_literal: true

module Api
  module V1
    module Webhooks
      class EnrichmentController < ApplicationController
        skip_before_action :authenticate_user!

        # POST /api/v1/webhooks/enrichment?pixel_id=px_...
        #
        # The pixel names the workspace the enrichment belongs to, either in the
        # URL configured at the provider or as "pixel_id" in the payload. The
        # shared secret says nothing about that, so a webhook naming no active
        # pixel is refused.
        def receive
          payload = request.body.read
          signature = request.headers["X-Webhook-Signature"]
          secret = ENV.fetch("ENRICHMENT_WEBHOOK_SECRET", nil)

          unless secret.present? && valid_signature?(payload, signature, secret)
            render json: { error: { code: "unauthorized", message: "Invalid signature" } }, status: :unauthorized
            return
          end

          data = JSON.parse(payload)
          unless data.is_a?(Hash)
            render json: { error: { code: "bad_request", message: "Payload must be a JSON object" } },
                   status: :bad_request
            return
          end

          # RejectNullBytes leaves signed webhooks to their controllers. The job
          # could not save the byte, and without it a field to match on could
          # name someone the provider did not.
          if RejectNullBytes.null_byte?([data, request.query_parameters["pixel_id"]])
            Rails.logger.warn("[EnrichmentWebhook] Refused: null byte in the payload or pixel_id")
            render json: { error: { code: "bad_request", message: "Payload contains a null byte" } },
                   status: :bad_request
            return
          end

          pixel = find_pixel(data)
          unless pixel
            Rails.logger.warn("[EnrichmentWebhook] Refused: no single active pixel_id in the URL or payload")
            render json: { error: { code: "unknown_pixel", message: "pixel_id must name one active pixel" } },
                   status: :unprocessable_content
            return
          end

          EnrichmentWebhookJob.perform_later(
            payload: data,
            provider: detect_provider(request.headers, data),
            pixel_id: pixel.pixel_id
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

        # The URL and the payload may both name the pixel, but must agree.
        def find_pixel(data)
          named = [request.query_parameters["pixel_id"], data["pixel_id"]].compact_blank.uniq
          return unless named.one? && named.first.is_a?(String)

          PixelConfig.active.find_by(pixel_id: named.first)
        end

        def detect_provider(headers, data)
          return "vector" if headers["X-Vector-Webhook"].present? || data.key?("vector_id")

          "unknown"
        end
      end
    end
  end
end
