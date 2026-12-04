# frozen_string_literal: true

# Controller: SessionsController
# Handles user login/logout via Devise JWT.
# Skips Pundit verification since authentication is managed by Devise.
module Api
  module V1
    module Auth
      class SessionsController < Devise::SessionsController
        respond_to :json

        # Skip Pundit - Devise handles auth for sessions
        skip_after_action :verify_authorized, raise: false
        skip_after_action :verify_policy_scoped, raise: false

        private

        # Responds to successful sign-in with user data and JWT token.
        def respond_with(current_user, _opts = {})
          if current_user.persisted?
            PosthogService.identify(user: current_user)
            PosthogService.capture(
              distinct_id: current_user.id,
              event: "user_signed_in",
              properties: {
                email: current_user.email,
                workspace_count: current_user.workspaces.count
              }
            )

            render json: {
              data: {
                id: current_user.id,
                type: "user",
                attributes: {
                  email: current_user.email,
                  display_name: current_user.display_name,
                  photo_url: current_user.photo_url,
                  job_title: current_user.job_title,
                  ai_instructions: current_user.ai_instructions,
                  confirmed: current_user.confirmed_at.present?,
                  superadmin: current_user.superadmin
                }
              },
              message: "Signed in successfully."
            }, status: :ok
          else
            render json: {
              error: { code: "unauthorized", message: "Invalid email or password." }
            }, status: :unauthorized
          end
        end

        # Every sign-out gets the same success. Devise passes the status it would
        # answer with, and passes :unauthorized whenever the session names no
        # user, which here is always, so it is not used. devise-jwt revokes the
        # request's token after this response.
        def respond_to_on_destroy(**)
          render json: { message: "Signed out successfully." }, status: :ok
        end
      end
    end
  end
end
