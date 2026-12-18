# frozen_string_literal: true

module Agents
  # Spending limits for agent runs, in US dollars per UTC day:
  #
  # - Each workspace: AGENTS_WORKSPACE_DAILY_USD (default 5), or the
  #   workspace's settings["agents"]["daily_budget_usd"], never above
  #   AGENTS_WORKSPACE_DAILY_MAX_USD (default 25).
  # - All workspaces together: AGENTS_GLOBAL_DAILY_USD (default 100).
  #
  # Costs are estimated from token counts (see Agents::Meter), so a limit can
  # be passed by up to one call.
  module Budget
    module_function

    def workspace_daily_usd(workspace)
      default = env_usd("AGENTS_WORKSPACE_DAILY_USD", 5)
      ceiling = env_usd("AGENTS_WORKSPACE_DAILY_MAX_USD", 25)
      chosen = workspace.settings.to_h.dig("agents", "daily_budget_usd")
      chosen = chosen.to_d if chosen.present? && chosen.to_s.match?(/\A\d+(\.\d+)?\z/)
      [chosen.is_a?(BigDecimal) ? chosen : default, ceiling].min
    end

    def global_daily_usd
      env_usd("AGENTS_GLOBAL_DAILY_USD", 100)
    end

    # What a new run in this workspace may still spend today: the smaller of
    # the workspace's and Olli's remaining allowance. Raises when none is left.
    def remaining_usd!(workspace)
      today = Time.current.utc.beginning_of_day
      workspace_left = workspace_daily_usd(workspace) - AgentRun.spent_usd(since: today, workspace: workspace)
      left = [workspace_left, global_remaining_usd!].min
      raise BudgetExceeded, "Today's agent budget is used up." unless left.positive?

      left
    end

    # What Olli's agents may still spend today, offline evals included. An
    # eval's runs count here only, not against the workspace whose briefs it
    # replays.
    def global_remaining_usd!
      left = global_daily_usd - AgentRun.spent_usd(since: Time.current.utc.beginning_of_day)
      raise BudgetExceeded, "Today's agent budget is used up." unless left.positive?

      left
    end

    def env_usd(name, default)
      value = ENV.fetch(name, nil)
      value.present? && value.match?(/\A\d+(\.\d+)?\z/) ? value.to_d : default.to_d
    end
  end
end
