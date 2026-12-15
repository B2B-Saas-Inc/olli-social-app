# frozen_string_literal: true

# The caller's weekly streak (spec 9.2, 12.4). Personal, like goals.
module Api
  module V1
    module Me
      class StreaksController < BaseController
        require_module :goals
        skip_after_action :verify_policy_scoped

        # GET /v1/workspaces/:workspace_id/me/streak
        def show
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          streak = ::Goals::Streak.new(current_workspace, current_user)
          render json: { data: { id: current_user.id, type: "streak", attributes: streak.as_json } }
        end
      end
    end
  end
end
