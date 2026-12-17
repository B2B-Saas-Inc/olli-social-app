# frozen_string_literal: true

module Agents
  # Runs the context steward for some of a workspace's authors. A person
  # asking from Settings passes themselves as +user_id+; upkeep passes none.
  class ContextStewardJob < ApplicationJob
    queue_as :low_priority

    def perform(workspace_id, author_ids, user_id = nil)
      workspace = Workspace.find_by(id: workspace_id)
      return unless workspace

      ContextSteward.run(workspace: workspace, user: User.find_by(id: user_id),
                         input: { "author_ids" => Array(author_ids) },
                         trigger: user_id ? "user" : "schedule")
    end
  end
end
