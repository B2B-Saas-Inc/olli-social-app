# frozen_string_literal: true

module Api
module V1
module Auth
class PasswordsController < Devise::PasswordsController
respond_to :json

    skip_before_action :authenticate_user!

    # POST /api/v1/auth/password  
    def create  
      self.resource = resource_class.send_reset_password_instructions(resource_params)  
      if successfully_sent?(resource)  
        render json: { message: "Password reset instructions have been sent." }, status: :ok  
      else  
        render json: {  
          error: {  
            code: "unprocessable_entity",  
            message: "Unable to send password reset.",  
            details: resource.errors.full_messages  
          }  
        }, status: :unprocessable_entity  
      end  
    end

    # PUT /api/v1/auth/password  
    def update  
      self.resource = resource_class.reset_password_by_token(resource_params)  
      if resource.errors.empty?  
        render json: { message: "Password has been reset successfully." }, status: :ok  
      else  
        render json: {  
          error: {  
            code: "unprocessable_entity",  
            message: "Password reset failed.",  
            details: resource.errors.full_messages  
          }  
        }, status: :unprocessable_entity  
      end  
    end  
  end  
end  
end
end

