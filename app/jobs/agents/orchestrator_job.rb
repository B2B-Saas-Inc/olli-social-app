# frozen_string_literal: true

module Agents
  # Runs a queued orchestrator run (see Api::V1::AgentRunsController).
  class OrchestratorJob < ApplicationJob
    queue_as :default

    def perform(agent_run_id)
      record = AgentRun.find_by(id: agent_run_id, status: "queued")
      return unless record

      Orchestrator.run(workspace: record.workspace, user: record.user, input: record.input, trigger: record.trigger,
                       record: record)
    rescue Halted, BudgetExceeded, UsageEnforcementService::QuotaExceededError => e
      Rails.logger.info("[Agents] Orchestrator run #{agent_run_id} not started: #{e.message}")
    end
  end
end
