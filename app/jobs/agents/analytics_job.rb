# frozen_string_literal: true

module Agents
  # Runs the analytics agent for a workspace. A person asking from Settings
  # passes themselves as +user_id+; the weekly upkeep passes none.
  class AnalyticsJob < ApplicationJob
    queue_as :low_priority

    def perform(workspace_id, user_id = nil)
      workspace = Workspace.find_by(id: workspace_id)
      return unless workspace

      Analytics.run(workspace: workspace, user: User.find_by(id: user_id), input: {},
                    trigger: user_id ? "user" : "schedule")
    end
  end
end
