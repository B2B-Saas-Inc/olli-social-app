# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class TwitterController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_configured_provider, only: [:authorize]
        before_action :require_x_plan, only: [:authorize]
        before_action :require_integration, only: [:disconnect]

        # GET /api/v1/workspaces/:workspace_id/integrations/twitter/authorize
        # account_type: "personal" (default) or "organization" for a company handle.
        def authorize
          dm_account = nil
          if params[:mailbox_account_id].present?
            dm_account = current_workspace.social_accounts.find(params[:mailbox_account_id])
            return forbidden unless dm_reconnect_allowed?(dm_account, current_user, current_workspace)
          end
          code_verifier = ::Twitter::OAuthService.generate_code_verifier
          state = encode_oauth_state(
            user_id: current_user.id,
            workspace_id: current_workspace.id,
            code_verifier: code_verifier,
            mailbox_account_id: dm_account&.id,
            account_type: dm_account || params[:account_type] == "organization" ? "organization" : "personal"
          )
          options = { state: state, code_verifier: code_verifier }
          if dm_account
            options[:dm_scopes] = CompanyMailbox.approved?(dm_account, "write") ? %w[dm.read dm.write] : %w[dm.read]
          end
          url = ::Twitter::OAuthService.new.authorization_url(**options)

          render json: { data: { authorize_url: url, state: state }, meta: {} }, status: :ok
        end

        # GET /api/v1/integrations/twitter/callback
        def callback
          complete_oauth do |state, user, workspace|
            ::Social::XAccess.check!(workspace)
            token = ::Twitter::OAuthService.new.exchange_code(code: params[:code], code_verifier: state[:code_verifier])

            if state[:mailbox_account_id]
              account = workspace.social_accounts.find(state[:mailbox_account_id])
              unless account.external_id == token[:user_id] && dm_reconnect_allowed?(account, user, workspace)
                raise ::Social::PublishError, "Reconnect the same approved company X account."
              end
            end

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

        def require_x_plan
          return if ::Social::XAccess.allowed?(current_workspace)

          render json: { error: ::Social::XAccess::MESSAGE, code: "feature_not_available",
                         feature: "x_publishing", upgrade_url: "/billing" }, status: :forbidden
        end

        def dm_reconnect_allowed?(account, user, workspace)
          flags = FeatureFlagService.flags_for(workspace: workspace, user: user)
          workspace.workspace_memberships.active_members.find_by(user: user)&.role_admin? &&
            flags["social_inbox"] == true && flags["company_social_inbox"] == true &&
            account.platform == "twitter" && account.user_id == user.id && account.account_type == "organization" &&
            CompanyMailbox.approved?(account, "read") &&
            ::Social::CompanyPages.new(workspace).chosen["twitter"] == account.external_id
        end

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
