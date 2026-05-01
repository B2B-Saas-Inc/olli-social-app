# frozen_string_literal: true

# Controller: RegistrationsController
# Handles user registration via Devise.
# Skips Pundit verification since registration is a public endpoint.
module Api
  module V1
    module Auth
      class RegistrationsController < Devise::RegistrationsController
        respond_to :json

        before_action :configure_sign_up_params, only: [:create]

        # Skip Pundit - registration is a public/Devise-managed endpoint
        skip_after_action :verify_authorized, raise: false
        skip_after_action :verify_policy_scoped, raise: false

        private

        # Responds to successful registration with user data.
        def respond_with(current_user, _opts = {})
          if current_user.persisted?
            PosthogService.identify(user: current_user)
            PosthogService.track_signup(user: current_user)

            render json: {
              data: {
                id: current_user.id,
                type: "user",
                attributes: {
                  email: current_user.email,
                  display_name: current_user.display_name,
                  confirmed: current_user.confirmed_at.present?,
                  created_at: current_user.created_at
                }
              },
              message: "Account created successfully. Please check your email for confirmation."
            }, status: :created
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Registration failed.",
                details: current_user.errors.full_messages
              }
            }, status: :unprocessable_content
          end
        end

        # Configures permitted parameters for sign up.
        def configure_sign_up_params
          devise_parameter_sanitizer.permit(:sign_up, keys: [:display_name])
        end
      end
    end
  end
end
