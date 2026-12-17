# frozen_string_literal: true

module Agents
  # Runs a queued orchestrator run (see Api::V1::AgentRunsController).
  class OrchestratorJob < ApplicationJob
    queue_as :default

    def perform(agent_run_id)
      record = AgentRun.find_by(id: agent_run_id, status: "queued")
      return unless record

      run = Orchestrator.run(workspace: record.workspace, user: record.user, input: record.input,
                             trigger: record.trigger, record: record)
      suggest_times(run)
    rescue Halted, BudgetExceeded, UsageEnforcementService::QuotaExceededError => e
      Rails.logger.info("[Agents] Orchestrator run #{agent_run_id} not started: #{e.message}")
    end

    private

    # The scheduling agent suggests a time for each draft the run saved.
    def suggest_times(run)
      ids = run.is_a?(AgentRun) && run.status == "succeeded" ? Array(run.output.to_h["drafts"]).pluck("draft_id").compact : []
      return if ids.empty? || Control.reason(Scheduler.agent_name, run.workspace)

      SchedulerJob.perform_later(run.workspace_id, ids, run.user_id, "agent")
    end
  end
end
