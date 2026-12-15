# frozen_string_literal: true

module Api
  module V1
    module Integrations
      class BlueskyController < BaseController
        OAuth = ::Bluesky::OAuthService
        skip_before_action :authenticate_user!, only: %i[callback metadata]
        skip_before_action :require_active_membership, only: :metadata
        before_action :require_configured_provider, only: %i[authorize metadata]

        def metadata
          render json: OAuth.metadata
        end

        def authorize
          oauth = OAuth.new
          verifier = SecureRandom.urlsafe_base64(48)
          pending = OAuth.encryptor.encrypt_and_sign([oauth.private_pem, verifier], expires_in: 10.minutes)
          access = mailbox_access(current_workspace, current_user, params[:mailbox_account_id])
          state = encode_oauth_state(user_id: current_user.id, workspace_id: current_workspace.id, **access, pending: pending)
          render json: { data: { authorize_url: oauth.authorize(state, verifier, extra: access.fetch(:mailbox_scopes, [])) } }
        rescue KeyError, Faraday::Error, JSON::ParserError, ::Social::PublishError
          render_error(OAuth::ERROR)
        end

        def callback
          complete_oauth do |state, user, workspace|
            raise ::Social::PublishError, OAuth::ERROR unless params[:iss] == OAuth::ISSUER

            pem, verifier = OAuth.encryptor.decrypt_and_verify(state.fetch(:pending))
            tokens = OAuth.new(pem).tokens(grant_type: "authorization_code", code: params.require(:code), code_verifier: verifier,
                                           redirect_uri: ENV.fetch("BLUESKY_REDIRECT_URI"))
            did = tokens.fetch("sub")
            pds, handle = OAuth.discover(did)
            verify_mailbox!(state, workspace, user, did)
            workspace.with_lock do
              connections = workspace.integrations.where(platform: "bluesky", user: user)
              connection = connections.find_by("platform_settings->>'did' = ?", did) || connections.build
              connection.update!(access_token: tokens.fetch("access_token"), refresh_token: [pem, tokens.fetch("refresh_token")].to_json,
                                 token_expires_at: Integer(tokens.fetch("expires_in")).seconds.from_now, status: :active, connected_at: Time.current,
                                 platform_settings: { did: did, pds: pds }, scopes: tokens.fetch("scope", "").split)
              ::Social::AccountSync.new(connection).upsert([{ external_id: did, account_type: "personal", name: handle, handle: handle }])
            end
          end
        end
      end
    end
  end
end
