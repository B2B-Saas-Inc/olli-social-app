# frozen_string_literal: true

# Olli's agents (see Agents::Base). Every run is recorded as an AgentRun and
# traced in PostHog.
module Agents
  # The agents are switched off for this workspace, or stopped by a kill switch.
  class Halted < StandardError; end

  # A run, a workspace or Olli as a whole has spent its allowance.
  class BudgetExceeded < StandardError; end
end
