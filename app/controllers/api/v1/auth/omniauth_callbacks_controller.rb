module Api
  module V1
    module Auth
      class OmniauthCallbacksController < ApplicationController
        skip_before_action :authenticate_user!
        skip_before_action :reject_disabled_user!

        # How long the web app has to trade a sign-in code for its JWT.
        EXCHANGE_CODE_TTL = 60.seconds

        # Where a sign-in that began in the mobile app or on the staging site
        # goes back to: each passes it as ?origin= when it opens
        # /auth/google_oauth2. Only these exact addresses, so the code is never
        # sent anywhere else; any other origin ends on the web app.
        APP_RETURN_URLS = %w[ollisocial://auth/callback https://staging.ollisocial.com/auth/callback].freeze

        # POST /auth/google_oauth2/callback
        # Processes the Google OAuth2 callback, creates or finds the user, and
        # redirects to the web app, or to the mobile app when it began there,
        # with a single-use code for POST /auth/exchange.
        # The JWT is never part of a URL, where proxies, browser history and
        # analytics would keep it.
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
            # MEDIUM-9: Reject disabled/suspended accounts at the OAuth level.
            # A disabled user should not be able to authenticate and receive a
            # fresh JWT token, even if their Google account is still valid.
            return redirect_to("#{return_url}?error=account_suspended", allow_other_host: true) if user.disabled_at.present?

            # Store OAuth tokens for future use
            store_oauth_token(user, auth_data)

            code = issue_exchange_code(user)

            redirect_to "#{return_url}?code=#{code}", allow_other_host: true
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Could not create account from Google.",
                details: user.errors.full_messages
              }
            }, status: :unprocessable_content
          end
        end

        # POST /auth/exchange
        # Trades the code from the sign-in redirect for a JWT. A code works once.
        def exchange
          user_id = redeem_exchange_code(params.require(:code).to_s)
          user = User.find_by(id: user_id) if user_id

          if user.nil?
            return render json: {
              error: { code: "unauthorized", message: "Invalid or expired code." }
            }, status: :unauthorized
          end

          # The account can be disabled between the redirect and the exchange.
          if user.disabled_at.present?
            return render json: {
              error: { code: "account_suspended", message: "Account suspended" }
            }, status: :unauthorized
          end

          token = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first

          render json: { data: { token: token } }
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
              message: "OAuth authentication failed."
            }
          }, status: :unauthorized
        end

        private

        # The mobile app's or staging site's callback when the sign-in began
        # there, otherwise the web app's.
        #
        # @return [String]
        def return_url
          origin = request.env["omniauth.origin"].to_s
          return origin if APP_RETURN_URLS.include?(origin)

          "#{ENV.fetch("FRONTEND_URL", "http://localhost:3001")}/auth/callback"
        end

        # @param user [User]
        # @return [String] a random code that redeems to this user once
        def issue_exchange_code(user)
          code = SecureRandom.urlsafe_base64(32)
          Rails.cache.write(exchange_cache_key(code), user.id, expires_in: EXCHANGE_CODE_TTL)
          code
        end

        # Of two requests holding the same code, only the one whose delete
        # removes the entry gets the user.
        #
        # @param code [String]
        # @return [String, nil] the user id, or nil if unknown, expired or used
        def redeem_exchange_code(code)
          key = exchange_cache_key(code)
          user_id = Rails.cache.read(key)
          user_id if user_id && Rails.cache.delete(key)
        end

        # A digest, so reading the cache table does not yield usable codes.
        def exchange_cache_key(code)
          "oauth_exchange:#{Digest::SHA256.hexdigest(code)}"
        end

        # Find an existing user by OAuth token or email, or create a new one.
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
