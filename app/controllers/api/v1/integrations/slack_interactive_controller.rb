# frozen_string_literal: true

# Controller: SlackInteractiveController
# Handles interactive payloads from Slack (button clicks, modals, etc.).
# Authentication is via Slack request signature (not user JWT).
module Api
  module V1
    module Integrations
      class SlackInteractiveController < ApplicationController
        # Use shared Slack signature verification concern.
        # This replaces the previous inline verify_slack_signature method
        # that failed to halt on invalid signatures (HIGH-6/HIGH-7 fix).
        include SlackVerifiable

        # Skip JWT auth - Slack interactive payloads authenticate via request signature
        skip_before_action :authenticate_user!

        # POST /api/v1/integrations/slack/interactive
        # Receives interactive component payloads from Slack.
        # Slack sends these as form-encoded with a "payload" JSON field.
        def create
          payload = JSON.parse(params[:payload])

          # Delegate interactive payload handling to the service layer
          result = ::Slack::InteractiveService.new.handle(payload)

          render json: result, status: :ok
        end
      end
    end
  end
end
