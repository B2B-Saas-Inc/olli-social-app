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
        def passthru
          render json: {
            error: { code: "not_found", message: "OAuth provider not configured." }
          }, status: :not_found
        end

        # GET /auth/failure (called by OmniAuth on provider errors)
        def failure
          render json: {
            error: {
              code: "unauthorized",
              message: "OAuth authentication failed: #{params[:message]}"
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
