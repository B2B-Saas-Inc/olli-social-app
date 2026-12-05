# frozen_string_literal: true

# Controller: ExtensionSnapshotsController
# Returns Chrome extension analytics snapshots for the current user.
# Authorized via workspace membership.
module Api
  module V1
    class ExtensionSnapshotsController < BaseController
      require_module :analytics

      # Skip policy_scope - index is scoped to current user, not a standard resource
      skip_after_action :verify_policy_scoped, only: :index

      # GET /v1/workspaces/:workspace_id/extension_snapshots
      # Returns snapshots for the current user in the workspace.
      def index
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        own = ExtensionAnalyticsSnapshot.where(user_id: current_user.id)
        personal = own.where(snapshot_type: %w[profile_views search_appearances ssi_score follower_growth],
                             workspace_id: current_user.workspace_memberships.active_members.select(:workspace_id))
        scope = own.where(workspace_id: current_workspace.id).or(personal)

        type = params[:snapshot_type].presence || params[:type].presence
        scope = scope.by_type(type) if type
        scope = scope.recent.limit(params.fetch(:limit, 30).to_i.clamp(1, 100))

        render json: {
          data: scope.map { |s| serialize_snapshot(s) }
        }
      end

      private

      def serialize_snapshot(snapshot)
        {
          id: snapshot.id,
          type: snapshot.snapshot_type,
          snapshot_type: snapshot.snapshot_type,
          data: snapshot.data,
          collected_at: snapshot.collected_at,
          created_at: snapshot.created_at
        }
      end
    end
  end
end
