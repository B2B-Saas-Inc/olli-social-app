# frozen_string_literal: true

module Api
  module V1
    module Integrations
      # A person's Figma sign-in, which Studio uses to bring frames in as
      # templates. Each member connects their own: Figma opens only the files
      # that person can open. It is kept in figma_connections, apart from the
      # social integrations, and the browser returns to Studio, not Settings.
      class FigmaController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_studio, except: [:callback]

        # GET /v1/workspaces/:workspace_id/integrations/figma/status
        def status
          connection = own_connection
          render json: { data: { configured: ::Figma::OAuthService.configured?, connected: connection.present?,
                                 handle: connection&.handle } }
        end

        # GET /v1/workspaces/:workspace_id/integrations/figma/authorize
        def authorize
          unless ::Figma::OAuthService.configured?
            return render_error("Figma imports are not set up on this server yet.", code: "platform_not_configured")
          end

          verifier, challenge = ::Figma::OAuthService.pkce_pair
          state = encode_oauth_state(user_id: current_user.id, workspace_id: current_workspace.id, code_verifier: verifier)
          render json: { data: { authorize_url: ::Figma::OAuthService.new.authorization_url(state: state, code_challenge: challenge) } }
        end

        # GET /v1/integrations/figma/callback
        def callback
          state = decode_oauth_state(params[:state])
          return redirect_to_studio(nil, error: "That sign-in link expired. Try connecting again.") unless state

          user = User.find(state[:user_id])
          workspace = user.workspaces.find(state[:workspace_id])
          ensure_active_member!(user, workspace)
          return redirect_to_studio(workspace, error: "The connection was cancelled.") if params[:code].blank?

          save_connection(workspace, user, ::Figma::OAuthService.new.exchange_code(params[:code], code_verifier: state[:code_verifier]))
          redirect_to_studio(workspace)
        rescue StandardError => e
          Rails.logger.error("[OAuth] figma callback failed: #{e.class}")
          Rails.error.report(e, handled: true, context: { user_id: user&.id, feature: "oauth_callback" })
          message = e.is_a?(::Figma::Error) || e.is_a?(::Social::PublishError) ? e.message : "Figma could not be connected. Try again."
          redirect_to_studio(workspace, error: message)
        end

        # DELETE /v1/workspaces/:workspace_id/integrations/figma/disconnect
        def disconnect
          own_connection&.destroy!
          render json: { data: { disconnected: true }, meta: {} }
        end

        private

        def own_connection
          current_workspace.figma_connections.find_by(user_id: current_user.id)
        end

        # Studio's own gates, as its endpoints apply them.
        def require_studio
          refusal = ::Ai::FeatureGate.new(workspace: current_workspace, user: current_user)
                                     .refusal(module_flag: :studio, plan_feature: :studio)
          render_error(refusal[:error], status: :forbidden, code: refusal[:code]) if refusal
        end

        def save_connection(workspace, user, tokens)
          connection = workspace.figma_connections.find_or_initialize_by(user_id: user.id)
          connection.assign_attributes(access_token: tokens[:access_token], refresh_token: tokens[:refresh_token],
                                       token_expires_at: tokens[:expires_at], figma_user_id: tokens[:user_id])
          connection.save!
          connection.update!(handle: ::Figma::Client.new(connection).me["handle"].to_s.slice(0, 120).presence)
        rescue ::Figma::Error
          # The sign-in stands without the name.
          nil
        end

        def redirect_to_studio(workspace, error: nil)
          path = workspace ? "/app/#{workspace.slug}/studio" : "/"
          query = { figma: error ? "error" : "connected" }
          query[:message] = error.truncate(200) if error
          redirect_to "#{ENV.fetch("FRONTEND_URL")}#{path}?#{query.to_query}", allow_other_host: true
        end
      end
    end
  end
end
