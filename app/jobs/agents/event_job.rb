# frozen_string_literal: true

module Agents
  # Handles one event from Agents::Events: decides whether an agent is needed
  # and runs it. What it decided is logged; the run, when there is one, is an
  # AgentRun with trigger "event".
  class EventJob < ApplicationJob
    queue_as :low_priority

    def perform(name, workspace_id, user_id = nil)
      workspace = Workspace.find_by(id: workspace_id)
      return unless workspace

      outcome = handle(name, workspace, User.find_by(id: user_id))
      Rails.logger.info("[Agents] Event #{name} in #{workspace_id}: " \
                        "#{outcome.is_a?(AgentRun) ? "#{outcome.agent} run #{outcome.id} #{outcome.status}" : outcome}")
    rescue Halted, BudgetExceeded, UsageEnforcementService::QuotaExceededError => e
      Rails.logger.info("[Agents] Event #{name} in #{workspace_id} started nothing: #{e.message}")
    end

    private

    def handle(name, workspace, user)
      case name
      when "post_published"
        return "no author" unless user

        Events::VoiceCardRefresh.new(workspace, user, event: name, new_posts: Events::VoiceCardRefresh::NEW_POSTS,
                                                      cooldown: 1.day).call
      when "writing_sample_added"
        return "no author" unless user

        Events::VoiceCardRefresh.new(workspace, user, event: name, new_posts: 1, cooldown: 1.hour).call
      when "metrics_synced"
        Events::InsightRefresh.new(workspace).call
      else
        "unknown event"
      end
    end
  end
end
