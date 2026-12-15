# frozen_string_literal: true

# Counts for the sidebar: the caller's unscheduled drafts and the open
# amplification requests they have not joined (spec 4.1).
module Api
  module V1
    class NavCountsController < BaseController
      skip_after_action :verify_policy_scoped

      # GET /v1/workspaces/:workspace_id/me/nav_counts
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        counts = Navigation::Counts.new(workspace: current_workspace, user: current_user).as_json
        render json: { data: { id: current_workspace.id, type: "nav_counts", attributes: counts } }
      end
    end
  end
end
