# frozen_string_literal: true

# Controller: ApiKeysController
# Manages API keys for the current user's profile.
# Authorizes using UserPolicy (self-service operations).
module Api
  module V1
    class ApiKeysController < BaseController
      before_action :check_api_access_available, only: :create
      before_action :require_workspace_admin!, only: %i[create destroy]

      # Skip policy_scope since index returns the user's own keys (not workspace-scoped)
      skip_after_action :verify_policy_scoped

      # GET /api/v1/profile/api_keys
      # Lists the current user's API keys.
      def index
        authorize current_user, :show?, policy_class: UserPolicy
        keys = current_user.api_keys.order(created_at: :desc)
        render json: { data: ApiKeySerializer.new(keys).serializable_hash[:data] }
      end

      # POST /api/v1/profile/api_keys
      # Creates a new API key for the current user.
      def create
        authorize current_user, :update?, policy_class: UserPolicy
        key = current_user.api_keys.build(api_key_params.merge(workspace: current_workspace))
        raw_token = key.generate_token

        if key.save
          render json: {
            data: ApiKeySerializer.new(key).serializable_hash[:data],
            meta: { token: raw_token, warning: "Store this token securely. It will not be shown again." }
          }, status: :created
        else
          render json: {
            error: { code: "unprocessable_entity", message: "Failed to create API key.", details: key.errors.full_messages }
          }, status: :unprocessable_content
        end
      end

      # DELETE /api/v1/profile/api_keys/:id
      # Revokes an API key.
      def destroy
        authorize current_user, :update?, policy_class: UserPolicy
        key = current_user.api_keys.find(params[:id])
        key.revoke!
        render json: { message: "API key revoked." }
      end

      private

      # Permitted parameters for API key creation.
      def api_key_params
        params.require(:api_key).permit(:name)
      end

      # Checks if the workspace plan supports API access.
      def check_api_access_available
        require_api_access!
      end
    end
  end
end
