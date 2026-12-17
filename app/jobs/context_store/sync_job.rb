# frozen_string_literal: true

module ContextStore
  # Mirrors a workspace's AI settings into its context store (see Sync), for
  # workspaces with agents on. Runs after a settings change and in upkeep.
  class SyncJob < ApplicationJob
    queue_as :low_priority

    def perform(workspace_id)
      workspace = Workspace.find_by(id: workspace_id)
      return unless workspace && Agents::Control.flag?(Agents::Control::ENABLE_FLAG, workspace)

      Sync.new(workspace).call
    end
  end
end
