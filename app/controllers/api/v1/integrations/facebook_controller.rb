# frozen_string_literal: true

module Api
  module V1
    module Integrations
      # Facebook Login. Grants publishing to the Pages the person manages; Meta
      # offers no API for posting to a personal profile.
      class FacebookController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_active_membership, only: [:authorize]
        before_action :require_configured_provider, only: [:authorize]

        # GET /api/v1/workspaces/:workspace_id/integrations/facebook/authorize
        def authorize
          state = encode_oauth_state(user_id: current_user.id, workspace_id: current_workspace.id)
          url = ::Meta::OAuthService.new.authorization_url(state: state)

          render json: { data: { authorize_url: url }, meta: {} }, status: :ok
        end

        # GET /api/v1/integrations/facebook/callback
        def callback
          complete_oauth do |_state, user, workspace|
            oauth = ::Meta::OAuthService.new
            token = oauth.exchange_code(params[:code])
            profile = oauth.profile(token[:access_token])
            pages = oauth.pages(token[:access_token])
            if pages.empty?
              raise ::Social::PublishError,
                    "No Facebook Page you can post to was shared. Select at least one Page when connecting."
            end

            integration = workspace.integrations.find_or_initialize_by(platform: "facebook", user: user)
            integration.assign_attributes(
              access_token: token[:access_token],
              token_expires_at: nil,
              scopes: ::Meta::OAuthService::SCOPES,
              status: :active,
              connected_at: Time.current,
              platform_settings: { "user_id" => profile["id"], "display_name" => profile["name"] }
            )
            integration.save!

            ::Social::AccountSync.new(integration).upsert(page_accounts(pages), replace: true)
          end
        end

        private

        def page_accounts(pages)
          pages.map do |page|
            { external_id: page["id"], account_type: "organization", name: page["name"],
              handle: page["username"], avatar_url: page.dig("picture", "data", "url"),
              access_token: page["access_token"] }
          end
        end
      end
    end
  end
end
