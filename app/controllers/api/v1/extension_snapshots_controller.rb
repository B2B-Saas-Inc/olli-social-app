# frozen_string_literal: true

module Api
  module V1
    class ExtensionSnapshotsController < BaseController
      # GET /v1/workspaces/:workspace_id/extension_snapshots
      # Returns the latest snapshot(s) for a given type, scoped to the current user
      def index
        scope = ExtensionAnalyticsSnapshot
          .where(workspace_id: current_workspace.id, user_id: current_user.id)

        scope = scope.by_type(params[:snapshot_type]) if params[:snapshot_type].present?

        snapshots = scope.recent.limit(10)

        render json: {
          data: snapshots.map { |s|
            {
              id: s.id,
              snapshot_type: s.snapshot_type,
              data: s.data,
              collected_at: s.collected_at
            }
          }
        }
      end
    end
  end
end
