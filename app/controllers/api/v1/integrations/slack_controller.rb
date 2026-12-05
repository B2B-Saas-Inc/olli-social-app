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
          complete_oauth do |_state, user, workspace|
            token_data = ::Slack::OAuthService.new.exchange_code(params[:code])

            ::Slack::Team.claim(token_data[:team_id], workspace) { save_connection(workspace, user, token_data) }
          end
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
          page = service.list_channels(
            types: params.fetch(:types, "public_channel"),
            limit: params.fetch(:limit, 100).to_i, cursor: params[:cursor]
          )

          if params[:for_amplification] == "true"
            team = ::Slack::Team.find(current_integration.platform_settings["team_id"])
            connection = team&.connection_in(current_workspace.id)
            if !connection || connection.refusal
              page[:channels] = []
            elsif team.shared?
              ids = current_workspace.slack_channel_links.where(team_id: team.id).pluck(:channel_id)
              page[:channels].select! { |channel| ids.include?(channel[:id]) }
            end
            page[:team_id] = team&.id
          end
          render json: {
            data: page,
            meta: { count: page[:channels].size }
          }, status: :ok
        end

        private

        def save_connection(workspace, user, token_data)
          integration = workspace.integrations.find_or_initialize_by(platform: "slack", user: user)
          # Signing in to the same team again keeps the connection's place: the
          # earliest connection decides which organization holds a team.
          unless integration.status_active? && integration.platform_settings["team_id"] == token_data[:team_id]
            integration.connected_at = Time.current
          end
          integration.assign_attributes(
            access_token: token_data[:access_token],
            refresh_token: token_data[:refresh_token],
            token_expires_at: token_data[:expires_at],
            scopes: token_data[:scope].to_s.split(/[\s,]+/),
            status: :active,
            platform_settings: slack_settings(token_data)
          )
          integration.save!
        end

        # platform_settings is not encrypted, so no token belongs in it. The bot
        # token is the connection's access_token.
        def slack_settings(token_data)
          {
            "team_id" => token_data[:team_id],
            "team_name" => token_data[:team_name],
            "bot_user_id" => token_data[:bot_user_id],
            "authed_user_id" => token_data[:authed_user_id]
          }
        end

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
