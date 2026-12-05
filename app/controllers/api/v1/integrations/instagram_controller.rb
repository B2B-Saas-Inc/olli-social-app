# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class InstagramController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_configured_provider, only: [:authorize]

        # GET /api/v1/workspaces/:workspace_id/integrations/instagram/authorize
        # account_type: "personal" (a creator, the default) or "organization"
        # (a brand). Meta does not say which an account is.
        def authorize
          state = encode_oauth_state(
            user_id: current_user.id,
            workspace_id: current_workspace.id,
            account_type: params[:account_type].presence_in(::SocialAccount::ACCOUNT_TYPES)
          )
          url = ::Instagram::OAuthService.new.authorization_url(state: state)

          render json: { data: { authorize_url: url }, meta: {} }, status: :ok
        end

        # GET /api/v1/integrations/instagram/callback
        def callback
          complete_oauth do |state, user, workspace|
            oauth = ::Instagram::OAuthService.new
            token = oauth.exchange_code(params[:code])
            business_id = oauth.business_id(token[:access_token])
            if business_id.empty?
              raise ::Social::PublishError,
                    "Meta returned no business portfolio. The Instagram login configuration must issue " \
                    "a business integration system user access token."
            end

            accounts = oauth.accounts(token[:access_token])
            if accounts.empty?
              raise ::Social::PublishError,
                    "No Instagram account was shared. Select a business or creator account when connecting."
            end

            integration = save_connection(workspace, user, business_id, token, accounts)
            # Personal is the narrower default: only its owner can post to it.
            account_type = state[:account_type] || "personal"
            ::Social::AccountSync.new(integration).upsert(social_accounts(accounts, account_type), replace: true)
          end
        end

        private

        # One connection per business portfolio, so a member can hold several.
        def save_connection(workspace, user, business_id, token, accounts)
          integration = workspace.integrations.where(platform: "instagram", user: user)
                                 .find_by("platform_settings->>'client_business_id' = ?", business_id) ||
                        workspace.integrations.build(platform: "instagram", user: user)
          integration.assign_attributes(
            access_token: token[:access_token],
            token_expires_at: token[:expires_at],
            scopes: ::Meta::OAuthService.granted_scopes(token[:access_token]),
            status: :active,
            connected_at: Time.current,
            # Named only when the connection holds one account.
            platform_settings: { "client_business_id" => business_id,
                                 "username" => (accounts.first["username"] if accounts.one?) }
          )
          integration.save!
          integration
        end

        def social_accounts(accounts, account_type)
          accounts.map do |account|
            { external_id: account["id"], account_type: account_type,
              name: account["name"].presence || account["username"].presence || "Instagram account",
              handle: account["username"], avatar_url: account["profile_picture_url"] }
          end
        end
      end
    end
  end
end
