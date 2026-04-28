# frozen_string_literal: true

module Api
module V1
module Auth
class ConfirmationsController < Devise::ConfirmationsController
respond_to :json

    skip_before_action :authenticate_user!

    # POST /api/v1/auth/confirmation  
    def create  
      self.resource = resource_class.send_confirmation_instructions(resource_params)  
      if successfully_sent?(resource)  
        render json: { message: "Confirmation instructions have been sent." }, status: :ok  
      else  
        render json: {  
          error: {  
            code: "unprocessable_entity",  
            message: "Unable to send confirmation.",  
            details: resource.errors.full_messages  
          }  
        }, status: :unprocessable_entity  
      end  
    end

    # GET /api/v1/auth/confirmation?confirmation_token=xxx  
    def show  
      self.resource = resource_class.confirm_by_token(params[:confirmation_token])  
      if resource.errors.empty?  
        render json: { message: "Email confirmed successfully." }, status: :ok  
      else  
        render json: {  
          error: {  
            code: "unprocessable_entity",  
            message: "Confirmation failed.",  
            details: resource.errors.full_messages  
          }  
        }, status: :unprocessable_entity  
      end  
    end  
  end  
end  
end
end

