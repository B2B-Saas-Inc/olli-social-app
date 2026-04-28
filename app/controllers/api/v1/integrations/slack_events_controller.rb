# frozen_string_literal: true

# Controller: SlackEventsController
# Handles incoming Slack Events API webhooks (e.g., message events,
# app_mention, url_verification challenges).
# Authentication is via Slack request signature (not user JWT).
module Api
  module V1
    module Integrations
      class SlackEventsController < ApplicationController
        # Use shared Slack signature verification concern.
        # This replaces the previous inline verify_slack_signature method
        # that failed to halt on invalid signatures (HIGH-6/HIGH-7 fix).
        include SlackVerifiable

        # Skip JWT auth - Slack webhooks authenticate via request signature
        skip_before_action :authenticate_user!

        # POST /api/v1/integrations/slack/events
        # Receives event payloads from Slack's Events API.
        # Must respond within 3 seconds to avoid Slack retries.
        def create
          payload = JSON.parse(request.body.read)

          # Handle Slack URL verification challenge during app setup
          if payload["type"] == "url_verification"
            render json: { challenge: payload["challenge"] }, status: :ok
            return
          end

          # Enqueue event processing asynchronously to meet Slack's 3-second deadline
          SlackEventJob.perform_later(payload)

          # Slack expects a 200 within 3 seconds
          head :ok
        end
      end
    end
  end
end
