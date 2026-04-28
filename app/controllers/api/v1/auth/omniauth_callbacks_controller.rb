# frozen_string_literal: true

module Api
  module V1
    module Auth
      # Handles OAuth callback flows for Google (and potentially other providers).
      #
      # This controller skips authenticate_user! since the user is not yet
      # authenticated. It implements its own disabled-account check before
      # issuing a JWT token.
      class OmniauthCallbacksController < ApplicationController
        skip_before_action :authenticate_user!
        skip_before_action :reject_disabled_user!

        # POST /auth/google_oauth2/callback
        #
        # Processes the Google OAuth2 callback, creates or finds the user,
        # and issues a JWT token via redirect.
# Controller: OmniauthCallbacksController
# Handles OAuth authentication callbacks (Google OAuth2).
#
# Security: Uses a short-lived opaque exchange code instead of passing
# the JWT token directly in the redirect URL. The JWT never appears in
# any URL, preventing it from being logged by servers, proxies, CDNs,
# and browser history.
#
# Flow:
#   1. User completes OAuth with Google
#   2. Server generates a single-use exchange code (60-second TTL)
#   3. Server redirects to frontend with ?code=xxx (opaque, not a JWT)
#   4. Frontend POSTs the code to /auth/exchange to receive the JWT
module Api
  module V1
    module Auth
      class OmniauthCallbacksController < ApplicationController
        skip_before_action :authenticate_user!

        # GET/POST /api/v1/auth/google_oauth2/callback
        # Processes the Google OAuth2 callback after successful authentication.
        # Generates a short-lived exchange code and redirects to the frontend.
        def google_oauth2
          auth_data = request.env["omniauth.auth"]

          if auth_data.blank?
            return render json: {
              error: { code: "unauthorized", message: "OAuth authentication failed." }
            }, status: :unauthorized
          end

          user = find_or_create_user_from_oauth(auth_data)
          user.confirm unless user.confirmed?

          # MEDIUM-9: Reject disabled/suspended accounts at the OAuth level.
          # A disabled user should not be able to authenticate and receive a
          # fresh JWT token, even if their Google account is still valid.
          if user.disabled_at.present?
            frontend_url = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
            return redirect_to(
              "#{frontend_url}/auth/callback?error=account_suspended",
              allow_other_host: true
            )
          end

          if user.persisted?
            # Store OAuth tokens for future use
            store_oauth_token(user, auth_data)

            # Generate JWT token
            token = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first

            frontend_url = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
            redirect_to "#{frontend_url}/auth/callback?token=#{token}", allow_other_host: true
          if user.persisted?
            # Store OAuth tokens for future API access
            store_oauth_token(user, auth_data)

            # Generate a short-lived, single-use exchange code.
            # The code is stored in Rails.cache with a 60-second TTL.
            # This prevents the JWT from appearing in any URL.
            code = generate_exchange_code(user)

            frontend_url = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
            redirect_to "#{frontend_url}/auth/callback?code=#{code}", allow_other_host: true
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Could not create account from Google.",
                details: user.errors.full_messages
              }
            }, status: :unprocessable_entity
          end
        end

        # GET /auth/:provider (fallback for unconfigured providers)
        # POST /api/v1/auth/exchange
        # Exchanges a short-lived opaque code for a JWT access token.
        # The code is single-use and expires after 60 seconds.
        # This endpoint allows the frontend to securely obtain the JWT
        # without it ever appearing in a URL.
        def exchange
          code = params.require(:code)

          # Look up the exchange code in the cache
          cache_key = "oauth_exchange:#{code}"
          user_id = Rails.cache.read(cache_key)

          if user_id.blank?
            return render json: {
              error: { code: "unauthorized", message: "Invalid or expired code" }
            }, status: :unauthorized
          end

          # Delete the code immediately to enforce single-use
          Rails.cache.delete(cache_key)

          # Find the user and generate the JWT
          user = User.find(user_id)
          token = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first

          render json: {
            data: {
              token: token,
              user: {
                id: user.id,
                email: user.email,
                display_name: user.display_name
              }
            }
          }
        rescue ActiveRecord::RecordNotFound
          render json: {
            error: { code: "unauthorized", message: "Invalid or expired code" }
          }, status: :unauthorized
        end

        # GET /api/v1/auth/google_oauth2
        # Passthru for OAuth provider routing.
        def passthru
          render json: {
            error: { code: "not_found", message: "OAuth provider not configured." }
          }, status: :not_found
        end

        # GET /auth/failure (called by OmniAuth on provider errors)
        # OAuth failure callback.
        def failure
          render json: {
            error: {
              code: "unauthorized",
              message: "OAuth authentication failed: #{params[:message]}"
              message: "OAuth authentication failed."
            }
          }, status: :unauthorized
        end

        private

        # Find an existing user by OAuth token or email, or create a new one.
        #
        # @param auth_data [OmniAuth::AuthHash] the OAuth response
        # @return [User]
        def find_or_create_user_from_oauth(auth_data)
          oauth_token = OAuthToken.find_by(provider: auth_data.provider, uid: auth_data.uid)
          return oauth_token.user if oauth_token
        # Generates a cryptographically secure exchange code and stores it
        # in the cache with a 60-second TTL, keyed to the user ID.
        # The code is URL-safe and 32 bytes of entropy (256 bits).
        def generate_exchange_code(user)
          code = SecureRandom.urlsafe_base64(32)
          cache_key = "oauth_exchange:#{code}"
          Rails.cache.write(cache_key, user.id, expires_in: 60.seconds)
          code
        end

        # Finds an existing user by OAuth provider/UID or email,
        # or creates a new user account from the OAuth data.
        def find_or_create_user_from_oauth(auth_data)
          oauth_token = OAuthToken.find_by(provider: auth_data.provider, uid: auth_data.uid)

          if oauth_token
            return oauth_token.user
          end

          user = User.find_by(email: auth_data.info.email)

          unless user
            user = User.new(
              email: auth_data.info.email,
              display_name: auth_data.info.name,
              photo_url: auth_data.info.image,
              password: Devise.friendly_token(32)
            )
            user.skip_confirmation!
            user.save!
          end

          user
        end

        # Persist the OAuth access/refresh tokens for the user.
        #
        # @param user [User]
        # @param auth_data [OmniAuth::AuthHash]
        # Stores or updates OAuth tokens (access, refresh) for the user.
        def store_oauth_token(user, auth_data)
          oauth_token = OAuthToken.find_or_initialize_by(
            user: user,
            provider: auth_data.provider
          )
          oauth_token.uid = auth_data.uid
          oauth_token.access_token = auth_data.credentials.token
          oauth_token.refresh_token = auth_data.credentials.refresh_token if auth_data.credentials.refresh_token
          oauth_token.expires_at = auth_data.credentials.expires_at ? Time.at(auth_data.credentials.expires_at) : nil
          oauth_token.scopes = auth_data.credentials.try(:scope)
          oauth_token.save!
        end
      end
    end
  end
end
