# frozen_string_literal: true

# Controller: IntegrationsController
# Lists active integrations for the current workspace.
# Authorized via workspace membership.
module Api
  module V1
    class IntegrationsController < BaseController
      # Skip policy_scope - we use authorize with workspace membership instead
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/integrations
      # Returns all active integrations for the workspace.
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        integrations = current_workspace.integrations.active_integrations

        render json: {
          data: IntegrationSerializer.new(integrations).serializable_hash[:data] || [],
          meta: { count: integrations.size }
        }, status: :ok
      end
    end
  end
end
