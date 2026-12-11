# frozen_string_literal: true

# The Dashboard's new blocks in one call (spec 10, 12.4): needs attention, the
# first next action, the streak, goals, items ready to share and the last 30 days.
module Api
  module V1
    module Me
      class DashboardsController < BaseController
        require_module :goals
        skip_after_action :verify_policy_scoped

        # GET /v1/workspaces/:workspace_id/me/dashboard
        def show
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          render json: { data: { id: current_user.id, type: "dashboard",
                                 attributes: ::Goals::Dashboard.new(current_workspace, current_user).as_json } }
        end
      end
    end
  end
end
