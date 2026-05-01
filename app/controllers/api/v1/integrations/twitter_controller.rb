# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class TwitterController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_integration, only: [:disconnect]

        # GET /api/v1/workspaces/:workspace_id/integrations/twitter/authorize
        def authorize
          oauth = ::Twitter::OAuthService.new
          auth_data = oauth.authorization_url(state: oauth_state)

          # Store PKCE code_verifier in session or encrypted state
          render json: {
            data: {
              authorize_url: auth_data[:url],
              state: auth_data[:state]
            },
            meta: {}
          }, status: :ok
        end

        # GET /api/v1/integrations/twitter/callback
        def callback
          state = decode_oauth_state(params[:state])
          return render_error("Invalid OAuth state", status: :bad_request, code: "invalid_state") unless state

          user = User.find(state[:user_id])
          workspace = user.workspaces.find(state[:workspace_id])

          oauth = ::Twitter::OAuthService.new
          token_data = oauth.exchange_code(
            code: params[:code],
            code_verifier: state[:code_verifier]
          )

          integration = workspace.integrations.find_or_initialize_by(
            platform: "twitter",
            user: user
          )

          integration.assign_attributes(
            access_token: token_data[:access_token],
            refresh_token: token_data[:refresh_token],
            token_expires_at: token_data[:expires_at],
            scopes: token_data[:scope],
            status: :active,
            connected_at: Time.current,
            platform_user_id: token_data[:user_id],
            platform_settings: {
              username: token_data[:username]
            }
          )

          integration.save!
          OnboardingService.new(user, workspace).complete_step("integration_connected")

          redirect_to "#{ENV.fetch("FRONTEND_URL")}/settings/integrations?platform=twitter&status=connected",
                      allow_other_host: true
        rescue StandardError => e
          Rails.logger.error("Twitter OAuth callback failed: #{e.message}")
          redirect_to "#{ENV.fetch("FRONTEND_URL")}/settings/integrations?platform=twitter&status=error&message=#{CGI.escape(e.message)}",
                      allow_other_host: true
        end

        # DELETE /api/v1/workspaces/:workspace_id/integrations/twitter/disconnect
        def disconnect
          current_integration.update!(status: :inactive, access_token: nil, refresh_token: nil, token_expires_at: nil)

          render json: {
            data: { disconnected: true },
            meta: {}
          }, status: :ok
        end

        private

        def oauth_state
          code_verifier = ::Twitter::OAuthService.generate_code_verifier
          encode_oauth_state(
            user_id: current_user.id,
            workspace_id: current_workspace.id,
            code_verifier: code_verifier
          )
        end
      end
    end
  end
end
