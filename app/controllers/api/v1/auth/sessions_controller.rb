module Api
module V1
module Auth
class SessionsController < Devise::SessionsController
respond_to :json

    private

    def respond_with(current_user, _opts = {})  
      if current_user.persisted?  
        render json: {  
          data: {  
            id: current_user.id,  
            type: "user",  
            attributes: {  
              email: current_user.email,  
              display_name: current_user.display_name,  
              photo_url: current_user.photo_url,  
              superadmin: current_user.superadmin,  
              confirmed: current_user.confirmed_at.present?,  
              created_at: current_user.created_at  
            }  
          },  
          message: "Signed in successfully."  
        }, status: :ok  
      else  
        render json: {  
          error: {  
            code: "unauthorized",  
            message: "Invalid email or password."  
          }  
        }, status: :unauthorized  
      end  
    end

    def respond_to_on_destroy  
      if request.headers["Authorization"].present?  
        render json: { message: "Signed out successfully." }, status: :ok  
      else  
        render json: {  
          error: {  
            code: "unauthorized",  
            message: "No active session found."  
          }  
        }, status: :unauthorized  
      end  
    end  
  end  
end  
end
end

