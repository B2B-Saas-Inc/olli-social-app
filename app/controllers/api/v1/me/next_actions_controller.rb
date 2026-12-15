# frozen_string_literal: true

# "Next for you" (spec 9.3, 12.4): up to three things for the caller to do.
module Api
  module V1
    module Me
      class NextActionsController < BaseController
        require_module :goals
        skip_after_action :verify_policy_scoped

        # GET /v1/workspaces/:workspace_id/me/next_actions
        def index
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          actions = ::Goals::NextActions.new(current_workspace, current_user).call
          render json: { data: actions.map { |action| { id: action[:id], type: "next_action", attributes: action.except(:id) } } }
        end
      end
    end
  end
end
