# frozen_string_literal: true

# Controller: ApiKeysController
# Manages API keys for the current user's profile.
# Authorizes using UserPolicy (self-service operations).
module Api
  module V1
    class ApiKeysController < BaseController
      before_action :refuse_agent_token, only: %i[create destroy]
      before_action :set_profile_workspace, only: %i[create destroy]
      before_action :enforce_active_subscription, :require_api_access!, only: :create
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
        permitted = params.permit(:name, api_key: [:name])
        name = permitted.dig(:api_key, :name) || permitted[:name]
        if params.key?(:newsletter_workspace_id)
          return forbidden if api_key_request? || !current_membership&.role_admin? ||
                              params[:newsletter_workspace_id] != current_workspace.id

          scope = current_workspace.id
        end
        result = ApiKey.generate_for(current_user, name: name, newsletter_workspace_id: scope)
        render json: {
          data: ApiKeySerializer.new(result.fetch(:api_key)).serializable_hash[:data],
          token: result.fetch(:token)
        }, status: :created
      rescue ActiveRecord::RecordInvalid => e
        render json: {
          error: { code: "unprocessable_entity", message: "Failed to create API key.", details: e.record.errors.full_messages }
        }, status: :unprocessable_content
      end

      # DELETE /api/v1/profile/api_keys/:id
      # Revokes an API key.
      def destroy
        authorize current_user, :update?, policy_class: UserPolicy
        key = current_user.api_keys.find(params[:id])
        key.destroy!
        head :no_content
      end

      private

      # An agent's access ends when the person disconnects it. A key it made
      # for itself would outlast that.
      def refuse_agent_token
        return unless agent_token_request?

        render_error("An AI agent cannot create or revoke API keys. Do this in the Olli web app.",
                     status: :forbidden, code: "agent_token_not_allowed")
      end

      # Evaluate plan and role against the same active membership.
      def workspace_identifier
        params[:newsletter_workspace_id] || super
      end

      def set_profile_workspace
        memberships = current_user.workspace_memberships.active_members
        memberships = memberships.where(workspace: current_workspace) if workspace_scoped?
        memberships = memberships.admins unless current_user.superadmin?
        workspaces = memberships.includes(workspace: { workspace_subscription: :subscription_plan }).map(&:workspace)
        @current_workspace = workspaces.find do |workspace|
          subscription = workspace.workspace_subscription
          (subscription&.manual_override? || subscription&.grants_access?) &&
            PlanFeatureService.new(workspace).feature_enabled?(:api_access)
        end || workspaces.first
      end
    end
  end
end
