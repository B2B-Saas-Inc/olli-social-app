# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class YoutubeController < BaseController
        OAuth = ::Youtube::OAuthService
        skip_before_action :authenticate_user!, only: :callback
        before_action :require_configured_provider, only: :authorize

        def authorize
          access = mailbox_access(current_workspace, current_user, params[:mailbox_account_id])
          state = encode_oauth_state(user_id: current_user.id, workspace_id: current_workspace.id, **access)
          render json: { data: { authorize_url: OAuth.authorize(state, extra: access.fetch(:mailbox_scopes, [])) } }
        rescue ::Social::PublishError
          forbidden
        end

        def callback
          complete_oauth do |state, user, workspace|
            tokens = OAuth.tokens(grant_type: "authorization_code", code: params.require(:code), redirect_uri: ENV.fetch("YOUTUBE_REDIRECT_URI"))
            raise ::Social::PublishError, OAuth::ERROR unless (OAuth::SCOPES - tokens.fetch("scope", "").split).empty?

            channel = OAuth.channel(tokens.fetch("access_token"))
            id = channel.fetch("id")

            verify_mailbox!(state, workspace, user, id)
            workspace.with_lock do
              connections = workspace.integrations.where(platform: "youtube", user: user)
              integration = connections.find_by("platform_settings->>'channel_id' = ?", id) || connections.build
              refresh = tokens["refresh_token"].presence || integration.refresh_token.presence || raise(::Social::PublishError, OAuth::ERROR)
              integration.update!(access_token: tokens.fetch("access_token"), refresh_token: refresh,
                                  token_expires_at: Integer(tokens.fetch("expires_in")).seconds.from_now,
                                  connected_at: Time.current, status: :active, scopes: tokens.fetch("scope").split,
                                  platform_settings: { channel_id: id })
              ::Social::AccountSync.new(integration).upsert([{ external_id: id, name: channel.fetch("snippet").fetch("title"),
                                                               avatar_url: channel.dig("snippet", "thumbnails", "default", "url"),
                                                               account_type: "personal" }])
            end
          end
        end
      end
    end
  end
end
