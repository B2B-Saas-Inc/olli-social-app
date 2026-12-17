# frozen_string_literal: true

module Agents
  # Whether an agent may run for a workspace, from PostHog feature flags:
  #
  # - ai-agents turns agents on for a workspace. Off when PostHog cannot answer.
  # - ai-agents-halt stops every agent everywhere, and ai-agents-halt-<agent>
  #   stops one agent.
  module Control
    ENABLE_FLAG = "ai-agents"
    HALT_FLAG = "ai-agents-halt"

    module_function

    def allowed?(agent, workspace)
      reason(agent, workspace).nil?
    end

    def ensure_allowed!(agent, workspace)
      problem = reason(agent, workspace)
      raise Halted, problem if problem
    end

    def reason(agent, workspace)
      return "Agents are not turned on for this workspace." unless flag?(ENABLE_FLAG, workspace)
      return "All agents are stopped." if flag?(HALT_FLAG, workspace)
      return "The #{agent} agent is stopped." if flag?("#{HALT_FLAG}-#{agent}", workspace)

      nil
    end

    def flag?(name, workspace)
      FeatureFlagService.enabled?(name, workspace: workspace)
    end
  end
end
