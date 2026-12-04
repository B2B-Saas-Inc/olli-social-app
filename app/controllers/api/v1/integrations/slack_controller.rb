# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class SlackController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_integration, only: %i[disconnect channels]

        # GET /api/v1/workspaces/:workspace_id/integrations/slack/authorize
        def authorize
          oauth = ::Slack::OAuthService.new
          url = oauth.authorization_url(state: oauth_state)

          render json: {
            data: { authorize_url: url },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/integrations/slack/callback
        def callback
          state = decode_oauth_state(params[:state])
          return render_error("Invalid OAuth state", status: :bad_request, code: "invalid_state") unless state

          user = User.find(state[:user_id])
          workspace = user.workspaces.find(state[:workspace_id])
          ensure_active_member!(user, workspace)

          oauth = ::Slack::OAuthService.new
          token_data = oauth.exchange_code(params[:code])

          integration = workspace.integrations.find_or_initialize_by(
            platform: "slack",
            user: user
          )

          integration.assign_attributes(
            access_token: token_data[:access_token],
            refresh_token: token_data[:refresh_token],
            token_expires_at: token_data[:expires_at],
            scopes: token_data[:scope],
            status: :active,
            connected_at: Time.current,
            platform_user_id: token_data[:authed_user_id],
            platform_settings: {
              team_id: token_data[:team_id],
              team_name: token_data[:team_name],
              bot_user_id: token_data[:bot_user_id],
              bot_token: token_data[:access_token],
              user_token: token_data[:user_access_token]
            }
          )

          integration.save!
          OnboardingService.new(user, workspace).complete_step("integration_connected")

          redirect_to "#{ENV.fetch("FRONTEND_URL")}/settings?tab=integrations&platform=slack&status=connected",
                      allow_other_host: true
        rescue StandardError => e
          Rails.logger.error("Slack OAuth callback failed: #{e.message}")
          redirect_to "#{ENV.fetch("FRONTEND_URL")}/settings?tab=integrations&platform=slack&status=error&message=#{CGI.escape(e.message)}",
                      allow_other_host: true
        end

        # DELETE /api/v1/workspaces/:workspace_id/integrations/slack/disconnect
        def disconnect
          current_integration.update!(status: :inactive, access_token: nil, refresh_token: nil, token_expires_at: nil)

          render json: {
            data: { disconnected: true },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/workspaces/:workspace_id/integrations/slack/channels
        def channels
          service = ::Slack::ChannelService.new(current_integration)
          channels_list = service.list_channels(
            types: params.fetch(:types, "public_channel"),
            limit: params.fetch(:limit, 100).to_i
          )

          render json: {
            data: channels_list,
            meta: { count: channels_list.size }
          }, status: :ok
        end

        private

        def oauth_state
          encode_oauth_state(
            user_id: current_user.id,
            workspace_id: current_workspace.id
          )
        end

        # Channel reads may use a teammate's connection. Disconnecting one may
        # do so only for workspace admins.
        def shared_integration_allowed?
          return true unless action_name == "disconnect"

          current_membership&.role_admin? || false
        end
      end
    end
  end
end
