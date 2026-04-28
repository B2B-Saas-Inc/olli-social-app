# frozen_string_literal: true

# Controller: SlackCommandsController
# Handles incoming Slack slash command webhooks.
# Authentication is via Slack request signature (not user JWT).
module Api
  module V1
    module Integrations
      class SlackCommandsController < ApplicationController
        # Use shared Slack signature verification concern.
        # This replaces the previous inline verify_slack_signature method
        # that failed to halt on invalid signatures (HIGH-6/HIGH-7 fix).
        include SlackVerifiable

        # Skip JWT auth - Slack commands authenticate via request signature
        skip_before_action :authenticate_user!

        # POST /api/v1/integrations/slack/commands
        # Receives slash command payloads from Slack.
        def create
          command = params[:command]
          text = params[:text]
          team_id = params[:team_id]
          user_id = params[:user_id]
          channel_id = params[:channel_id]
          response_url = params[:response_url]
          trigger_id = params[:trigger_id]

          # Delegate command handling to the service layer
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
      end
    end
  end
end
