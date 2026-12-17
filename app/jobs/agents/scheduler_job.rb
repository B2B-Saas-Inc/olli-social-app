# frozen_string_literal: true

module Agents
  # Asks the scheduling agent to suggest times for drafts: after the
  # orchestrator saves agent drafts, or when someone asks from Drafts.
  class SchedulerJob < ApplicationJob
    queue_as :default

    # trigger: "agent" when another agent's run asks; otherwise who asked decides.
    def perform(workspace_id, draft_ids, user_id = nil, trigger = nil)
      workspace = Workspace.find_by(id: workspace_id)
      return unless workspace
      return if Scheduler.timeable(workspace, draft_ids).none?

      user = user_id && User.find_by(id: user_id)
      Scheduler.run(workspace: workspace, user: user, input: { "draft_ids" => draft_ids },
                    trigger: trigger || (user ? "user" : "agent"))
    rescue Halted, BudgetExceeded, UsageEnforcementService::QuotaExceededError => e
      Rails.logger.info("[Agents] Scheduler for workspace #{workspace_id} not started: #{e.message}")
    end
  end
end
