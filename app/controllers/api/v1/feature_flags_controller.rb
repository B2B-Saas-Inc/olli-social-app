# frozen_string_literal: true

# Controller: FeatureFlagsController
# Returns feature flags for the current workspace/user context.
# Read-only endpoint authorized via workspace membership.
module Api
  module V1
    class FeatureFlagsController < BaseController
      # This is a single-action controller (index only) but the action
      # name is :index. Authorize via workspace membership.
      skip_after_action :verify_policy_scoped, only: :index

      # GET /api/v1/workspaces/:workspace_id/feature_flags
      # Returns all feature flags and their states for the current context.
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        flags = FeatureFlagService.flags_for(
          workspace: current_workspace,
          user: current_user
        )
        render json: { data: flags }
      end
    end
  end
end
