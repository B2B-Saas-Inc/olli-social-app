# frozen_string_literal: true

# Controller: ConfirmationsController
# Handles email confirmation via Devise.
# Skips Pundit verification since confirmation is a public endpoint.
module Api
  module V1
    module Auth
      class ConfirmationsController < Devise::ConfirmationsController
        include AccountEmailRequest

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
            render json: { message: "Email confirmed." }, status: :ok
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
        # Resends the confirmation email if the address is waiting for one.
        # The answer is the same when it is not.
        def create
          request_account_email :confirmation,
                                sent: "If this address is waiting for confirmation, we sent it a new link.",
                                refused: "Could not send confirmation email."
        end
      end
    end
  end
end
