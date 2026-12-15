# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class ThreadsController < BaseController
        skip_before_action :authenticate_user!, only: :callback
        before_action :require_configured_provider, only: :authorize

        def authorize
          access = mailbox_access(current_workspace, current_user, params[:mailbox_account_id])
          state = encode_oauth_state(user_id: current_user.id, workspace_id: current_workspace.id, **access)
          render json: { data: { authorize_url: ::Threads::OAuthService.authorization_url(state, extra: access.fetch(:mailbox_scopes, [])) } }
        rescue ::Social::PublishError
          forbidden
        end

        def callback
          complete_oauth do |state, user, workspace|
            profile, token, expires_at = ::Threads::OAuthService.exchange(params.require(:code))
            id = profile.fetch("id").to_s

            verify_mailbox!(state, workspace, user, id)
            workspace.with_lock do
              integration = workspace.integrations.where(platform: "threads", user: user)
                                     .find_by("platform_settings->>'user_id' = ?", id) ||
                            workspace.integrations.build(platform: "threads", user: user)
              # Threads grants every permission the sign-in asks for, so the
              # requested list is what the token holds.
              integration.update!(access_token: token, token_expires_at: expires_at, status: :active,
                                  connected_at: Time.current, scopes: ::Threads::OAuthService::SCOPES | state.fetch(:mailbox_scopes, []),
                                  platform_settings: { user_id: id })
              ::Social::AccountSync.new(integration).upsert([{ external_id: id, name: profile.fetch("username"),
                                                               handle: profile.fetch("username"), account_type: "personal" }])
            end
          end
        end
      end
    end
  end
end
