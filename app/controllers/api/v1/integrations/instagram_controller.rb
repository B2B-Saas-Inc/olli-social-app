# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class InstagramController < Api::V1::Integrations::BaseController
        skip_before_action :authenticate_user!, only: [:callback]
        before_action :require_active_membership, only: [:authorize]
        before_action :require_configured_provider, only: [:authorize]

        # GET /api/v1/workspaces/:workspace_id/integrations/instagram/authorize
        # account_type: "personal" (a creator) or "organization" (a brand).
        # Left out, Instagram's own account type decides.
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
            profile = oauth.profile(token[:access_token])
            ig_id = (profile["user_id"] || profile["id"]).to_s
            raise ::Social::PublishError, "Instagram returned no account id." if ig_id.empty?

            integration = workspace.integrations.where(platform: "instagram", user: user)
                                   .find_by("platform_settings->>'user_id' = ?", ig_id) ||
                          workspace.integrations.build(platform: "instagram", user: user)
            integration.assign_attributes(
              access_token: token[:access_token],
              token_expires_at: token[:expires_at],
              scopes: ::Instagram::OAuthService::SCOPES,
              status: :active,
              connected_at: Time.current,
              platform_settings: { "user_id" => ig_id, "username" => profile["username"] }
            )
            integration.save!

            account_type = state[:account_type] ||
                           (profile["account_type"].to_s.casecmp?("BUSINESS") ? "organization" : "personal")
            ::Social::AccountSync.new(integration).upsert(
              [{ external_id: ig_id, account_type: account_type,
                 name: profile["name"].presence || profile["username"], handle: profile["username"],
                 avatar_url: profile["profile_picture_url"] }]
            )
          end
        end
      end
    end
  end
end
