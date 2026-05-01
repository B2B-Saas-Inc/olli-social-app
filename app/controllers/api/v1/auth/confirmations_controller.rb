# frozen_string_literal: true

# Controller: ConfirmationsController
# Handles email confirmation via Devise.
# Skips Pundit verification since confirmation is a public endpoint.
module Api
  module V1
    module Auth
      class ConfirmationsController < Devise::ConfirmationsController
        respond_to :json

        skip_before_action :authenticate_user!

        # Skip Pundit - confirmation is a public/Devise-managed endpoint
        skip_after_action :verify_authorized, raise: false
        skip_after_action :verify_policy_scoped, raise: false

        # GET /api/v1/auth/confirmation?confirmation_token=xxx
        # Confirms the user's email address.
        def show
          self.resource = resource_class.confirm_by_token(params[:confirmation_token])
          if resource.errors.empty?
            frontend_url = ENV.fetch("FRONTEND_URL", "http://localhost:3001")
            redirect_to "#{frontend_url}/auth/confirmed", allow_other_host: true
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Confirmation failed.",
                details: resource.errors.full_messages
              }
            }, status: :unprocessable_content
          end
        end

        # POST /api/v1/auth/confirmation
        # Resends the confirmation email.
        def create
          self.resource = resource_class.send_confirmation_instructions(resource_params)
          if successfully_sent?(resource)
            render json: { message: "Confirmation email sent." }, status: :ok
          else
            render json: {
              error: {
                code: "unprocessable_entity",
                message: "Could not send confirmation email.",
                details: resource.errors.full_messages
              }
            }, status: :unprocessable_content
          end
        end
      end
    end
  end
end
