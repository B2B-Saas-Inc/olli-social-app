# frozen_string_literal: true

# Controller: Api::V1::PointsController
# Provides endpoints for user point balance queries within a workspace.
# Points are earned through gamification activities (posting, engagement)
# and can be redeemed for incentive rewards.
module Api
  module V1
    class PointsController < BaseController
      require_module :incentives

      # Skip Pundit policy_scope check -- balance is a singular resource lookup,
      # not a collection. Authorization is handled via WorkspaceMemberPolicy.
      skip_after_action :verify_policy_scoped

      # GET /v1/workspaces/:workspace_id/points/balance
      # Returns the current user's point balance in this workspace.
      def balance
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy

        user_balance = UserPointBalance.find_or_initialize_by(
          user: current_user,
          workspace: current_workspace
        )

        render json: {
          data: {
            available_points: user_balance.available_points,
            total_earned: user_balance.total_earned,
            total_redeemed: user_balance.total_redeemed
          }
        }
      end
    end
  end
end
