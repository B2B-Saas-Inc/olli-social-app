# frozen_string_literal: true

# Credits what one workspace's points ledger is missing (see Points::Reconcile).
class PointsReconcileJob < ApplicationJob
  queue_as :low_priority

  def perform(workspace_id)
    workspace = Workspace.find_by(id: workspace_id)
    return unless workspace

    result = Points::Reconcile.new(workspace).call
    Rails.logger.info("[PointsReconcileJob] workspace #{workspace_id}: #{result.entries} entries, #{result.points} points")
  end
end
