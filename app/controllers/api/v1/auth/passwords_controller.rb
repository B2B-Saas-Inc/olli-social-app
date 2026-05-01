# frozen_string_literal: true

# Controller: PasswordsController
# Handles password reset via Devise.
# Skips Pundit verification since password reset is a public endpoint.
module Api
  module V1
    module Auth
      class PasswordsController < Devise::PasswordsController
        respond_to :json

        skip_before_action :authenticate_user!

        # Skip Pundit - password reset is a public/Devise-managed endpoint
        skip_after_action :verify_authorized, raise: false
        skip_after_action :verify_policy_scoped, raise: false

        # POST /api/v1/auth/password
        # Sends password reset instructions to the user's email.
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
            }, status: :unprocessable_content
          end
        end

        # PUT /api/v1/auth/password
        # Resets the password using the token from the email.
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
            }, status: :unprocessable_content
          end
        end
      end
    end
  end
end
