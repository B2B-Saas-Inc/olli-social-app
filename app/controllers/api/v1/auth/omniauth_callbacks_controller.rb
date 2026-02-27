module Api
module V1
module Auth
class OmniauthCallbacksController < ApplicationController
skip_before_action :authenticate_user!

    def google_oauth2  
      auth_data = request.env["omniauth.auth"]

      if auth_data.blank?  
        return render json: {  
          error: { code: "unauthorized", message: "OAuth authentication failed." }  
        }, status: :unauthorized  
      end

      user = find_or_create_user_from_oauth(auth_data)

      if user.persisted?  
        # Store OAuth tokens  
        store_oauth_token(user, auth_data)

        # Generate JWT token  
        token = Warden::JWTAuth::UserEncoder.new.call(user, :user, nil).first

        render json: {  
          data: {  
            id: user.id,  
            type: "user",  
            attributes: {  
              email: user.email,  
              display_name: user.display_name,  
              photo_url: user.photo_url,  
              confirmed: user.confirmed_at.present?,  
              created_at: user.created_at  
            }  
          },  
          token: token,  
          message: "Signed in with Google successfully."  
        }, status: :ok  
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

    def passthru  
      render json: {  
        error: { code: "not_found", message: "OAuth provider not configured." }  
      }, status: :not_found  
    end

    def failure  
      render json: {  
        error: {  
          code: "unauthorized",  
          message: "OAuth authentication failed: #{params[:message]}"  
        }  
      }, status: :unauthorized  
    end

    private

    def find_or_create_user_from_oauth(auth_data)  
      oauth_token = OauthToken.find_by(provider: auth_data.provider, uid: auth_data.uid)

      if oauth_token  
        return oauth_token.user  
      end

      user = User.find_by(email: auth_data.info.email)

      unless user  
        user = User.new(  
          email: auth_data.info.email,  
          display_name: auth_data.info.name,  
          photo_url: auth_data.info.image,  
          password: Devise.friendly_token(32),  
          confirmed_at: Time.current # Auto-confirm Google users  
        )  
        user.save!  
      end

      user  
    end

    def store_oauth_token(user, auth_data)  
      oauth_token = OauthToken.find_or_initialize_by(  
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

