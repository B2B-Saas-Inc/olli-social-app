# frozen_string_literal: true

module Api
  module V1
    module Webhooks
      class StripeController < ApplicationController
        skip_before_action :authenticate_user!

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

          # Enqueue for async processing - never process webhooks synchronously
          StripeWebhookJob.perform_later(
            event_id: event.id,
            event_type: event.type,
            data: event.data.object.to_hash.deep_stringify_keys
          )

          head :ok
        end
      end
    end
  end
end
