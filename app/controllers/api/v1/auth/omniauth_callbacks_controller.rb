# frozen_string_literal: true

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

        # OAuth failure callback.
        def failure
          render json: {
            error: {
              code: "unauthorized",
              message: "OAuth authentication failed."
            }
          }, status: :unauthorized
        end

        private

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
