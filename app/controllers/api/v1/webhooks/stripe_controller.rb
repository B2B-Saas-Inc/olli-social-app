# frozen_string_literal: true

module Api
  module V1
    module Webhooks
      class StripeController < ApplicationController
        skip_before_action :authenticate_user!

        # Where StripeWebhookJob reads text in an event's object. A handler that
        # reads another string adds its path here.
        FIELDS_READ = [
          ["id"], ["customer"], ["status"], ["subscription"], ["hosted_invoice_url"],
          %w[metadata workspace_id], %w[parent subscription_details subscription],
          ["items", "data", 0, "price", "id"], ["items", "data", 0, "plan", "id"],
          ["items", "data", 0, "price", "recurring", "interval"]
        ].freeze

        # POST /api/v1/webhooks/stripe
        def receive
          payload = request.body.read
          sig_header = request.headers["Stripe-Signature"]

          begin
            event = ::Stripe::Webhook.construct_event(
              payload,
              sig_header,
              ENV.fetch("STRIPE_WEBHOOK_SECRET")
            )
          rescue JSON::ParserError
            render json: { error: { code: "bad_request", message: "Invalid payload" } }, status: :bad_request
            return
          rescue ::Stripe::SignatureVerificationError
            render json: { error: { code: "unauthorized", message: "Invalid signature" } }, status: :unauthorized
            return
          end

          data = event.data.object.to_hash.deep_stringify_keys

          # RejectNullBytes leaves signed webhooks to their controllers. The job
          # could not look up or save one of these values, so it would fail after
          # Stripe was told the event had arrived. Text the job never reads is
          # not judged: a null byte there must not cost a billing event.
          if null_byte_in_fields_read?(event.id, data)
            Rails.logger.warn("[StripeWebhook] Refused #{event.id.inspect}: null byte in a value the job reads")
            render json: { error: { code: "bad_request", message: "Payload contains a null byte" } },
                   status: :bad_request
            return
          end

          # Enqueue for async processing - never process webhooks synchronously
          StripeWebhookJob.perform_later(event_id: event.id, event_type: event.type, data: data)

          head :ok
        end

        private

        def null_byte_in_fields_read?(event_id, data)
          RejectNullBytes.null_byte?([event_id, *FIELDS_READ.map { |path| value_at(data, path) }])
        end

        # Hash#dig raises on an event whose object is shaped differently.
        def value_at(data, path)
          path.reduce(data) do |node, key|
            node[key] if node.is_a?(Hash) || (node.is_a?(Array) && key.is_a?(Integer))
          end
        end
      end
    end
  end
end
