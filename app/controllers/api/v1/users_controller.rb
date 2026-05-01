# frozen_string_literal: true

# Controller: UsersController
# Manages the current user's own profile (show, update, destroy).
# Authorizes against the current user record.
module Api
  module V1
    class UsersController < BaseController
      # Profile is not workspace-scoped, skip workspace verification
      skip_before_action :set_current_workspace, raise: false

      # Profile actions don't have an index, skip policy_scope verification
      skip_after_action :verify_policy_scoped

      # GET /api/v1/profile
      # Returns the current user's profile.
      def show
        authorize current_user, :show?, policy_class: UserPolicy
        render_resource(current_user, UserSerializer)
      end

      # PATCH /api/v1/profile
      # Updates the current user's profile.
      def update
        authorize current_user, :update?, policy_class: UserPolicy
        if current_user.update(user_params)
          render_resource(current_user, UserSerializer)
        else
          render json: {
            error: {
              code: "unprocessable_entity",
              message: "Update failed.",
              details: current_user.errors.full_messages
            }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/profile
      # Deletes the current user's account.
      def destroy
        authorize current_user, :destroy?, policy_class: UserPolicy
        current_user.destroy!
        render json: { message: "Account deleted successfully." }, status: :ok
      end

      private

      # Permitted parameters for profile updates.
      def user_params
        params.require(:user).permit(:display_name, :photo_url)
      end
    end
  end
end
