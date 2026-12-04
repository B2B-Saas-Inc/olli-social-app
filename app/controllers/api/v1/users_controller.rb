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
        render_own_profile
      end

      # PATCH /api/v1/profile
      # Updates the current user's profile.
      def update
        authorize current_user, :update?, policy_class: UserPolicy
        if current_user.update(user_params)
          render_own_profile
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
      # Deletes the current user's account. Needs a signed-in session and
      # current_password, so a leaked API key or session token is not enough.
      # Someone who signed up with Google sets a password through the password
      # reset email first.
      def destroy
        authorize current_user, :destroy?, policy_class: UserPolicy
        return refuse_deletion_by_api_key if api_key_request?
        return refuse_deletion_without_password unless current_password_given?
        return refuse_deletion_of_workspace_owner if current_user.owned_workspaces.exists?
        return refuse_deletion_with_audit_records if current_user.admin_audit_logs.exists?

        current_user.destroy!
        render json: { message: "Account deleted successfully." }, status: :ok
      end

      private

      def render_own_profile
        render_resource(current_user, UserSerializer, params: { own_profile: true })
      end

      def current_password_given?
        password = params[:current_password]
        password.is_a?(String) && current_user.valid_password?(password)
      end

      def refuse_deletion_by_api_key
        render_error("An API key cannot delete an account. Sign in to delete it.",
                     status: :forbidden, code: "api_key_not_allowed")
      end

      # Not a 401: the session is good, and clients sign out on one.
      def refuse_deletion_without_password
        render_error("Enter your current password to delete your account. If you signed up with Google, " \
                     "set a password first with \"Forgot password\".",
                     status: :unprocessable_content, code: "invalid_current_password")
      end

      def refuse_deletion_of_workspace_owner
        render_error("Delete the workspaces you own before deleting your account.",
                     status: :unprocessable_content, code: "owns_workspaces",
                     details: { owned_workspaces: current_user.owned_workspaces.order(:name).pluck(:name) })
      end

      def refuse_deletion_with_audit_records
        render_error("This account has admin audit records, which are kept, so it cannot be deleted.",
                     status: :unprocessable_content, code: "has_admin_audit_records")
      end

      # Permitted parameters for profile updates.
      def user_params
        params.require(:user).permit(:display_name, :photo_url, :job_title, :ai_instructions)
      end
    end
  end
end
