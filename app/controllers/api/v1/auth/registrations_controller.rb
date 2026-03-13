# frozen_string_literal: true

module Api
  module V1
    module Auth
      class RegistrationsController < Devise::RegistrationsController
        respond_to :json

        before_action :configure_sign_up_params, only: [:create]

        private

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
            }, status: :unprocessable_entity
          end
        end

        def configure_sign_up_params
          devise_parameter_sanitizer.permit(:sign_up, keys: [:display_name, :referred_by_id])
        end
      end
    end
  end
end
