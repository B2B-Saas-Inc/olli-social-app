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
      tell_authors(run)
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

    # Each author with drafts waiting for their approval hears about it, except
    # the person who asked for the run and is watching it.
    def tell_authors(run)
      return unless run.is_a?(AgentRun) && run.status == "succeeded"

      ids = Array(run.output.to_h["drafts"]).pluck("draft_id").compact
      waiting = run.workspace.drafts.where(id: ids).waiting_for_approval.includes(:user).group_by(&:user)
      waiting.each do |author, drafts|
        next if author.nil? || (author.id == run.user_id && run.trigger == "user")

        notify(run.workspace, author, drafts.size)
      end
    end

    def notify(workspace, author, count)
      NotificationService.new(workspace: workspace).notify(
        user: author, notification_type: "agent_drafts_waiting", link: "/approvals",
        title: "Olli's agents wrote #{count == 1 ? "a post" : "#{count} posts"} for you",
        body: "Read #{count == 1 ? "it" : "them"} in Approvals. Nothing goes out until you approve it."
      )
    rescue StandardError => e
      Rails.logger.warn("[Agents] Could not tell #{author.id} about waiting drafts: #{e.message}")
    end
  end
end
