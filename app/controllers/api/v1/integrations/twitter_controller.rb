# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class TwitterController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_configured_provider, only: [:authorize]
        before_action :require_integration, only: [:disconnect]

        # GET /api/v1/workspaces/:workspace_id/integrations/twitter/authorize
        # account_type: "personal" (default) or "organization" for a company handle.
        def authorize
          code_verifier = ::Twitter::OAuthService.generate_code_verifier
          state = encode_oauth_state(
            user_id: current_user.id,
            workspace_id: current_workspace.id,
            code_verifier: code_verifier,
            account_type: params[:account_type] == "organization" ? "organization" : "personal"
          )
          url = ::Twitter::OAuthService.new.authorization_url(state: state, code_verifier: code_verifier)

          render json: { data: { authorize_url: url, state: state }, meta: {} }, status: :ok
        end

        # GET /api/v1/integrations/twitter/callback
        def callback
          complete_oauth do |state, user, workspace|
            token = ::Twitter::OAuthService.new.exchange_code(code: params[:code], code_verifier: state[:code_verifier])

            # One connection per X account, so a member can hold their own
            # handle and the company's.
            integration = workspace.integrations.where(platform: "twitter", user: user)
                                   .find_by("platform_settings->>'user_id' = ?", token[:user_id]) ||
                          workspace.integrations.build(platform: "twitter", user: user)
            integration.assign_attributes(
              access_token: token[:access_token],
              refresh_token: token[:refresh_token],
              token_expires_at: token[:expires_at],
              scopes: token[:scope].to_s.split,
              status: :active,
              connected_at: Time.current,
              platform_settings: { "user_id" => token[:user_id], "username" => token[:username] }
            )
            integration.save!

            ::Social::AccountSync.new(integration).upsert(
              [{ external_id: token[:user_id], account_type: state[:account_type],
                 name: token[:name].presence || token[:username], handle: token[:username],
                 avatar_url: token[:avatar_url] }]
            )
          end
        end

        # DELETE /api/v1/workspaces/:workspace_id/integrations/twitter/disconnect
        def disconnect
          current_integration.disconnect!

          render json: { data: { disconnected: true }, meta: {} }, status: :ok
        end

        private

        # A connection waiting to be reconnected can still be removed.
        def integration_statuses
          action_name == "disconnect" ? %i[active error] : super
        end

        def shared_integration_allowed?
          current_membership&.role_admin? || false
        end
      end
    end
  end
end
