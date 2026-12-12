# frozen_string_literal: true

module Posting
  # The posting-window events of spec 17. ProductEvent adds workspace_id, role
  # and plan.
  module Telemetry
    module_function

    def window_saved(window, user:)
      ProductEvent.capture("posting_window_saved", user: user, workspace: window.workspace, properties: {
                             timing_mode: window.timing_mode, platforms_count: Array(window.platforms).size,
                             has_team: window.team_id.present?
                           })
    end

    # A post scheduled outside the windows, with the policy that let it through.
    # warnings: the window check's results for a post that has been saved.
    def scheduled_outside(warnings, workspace:, user:)
      return if Array(warnings).none? { |warning| warning.is_a?(Hash) && warning[:code] == WindowCheck::CODE }

      ProductEvent.capture("posted_outside_window", user: user, workspace: workspace,
                                                    properties: { policy: Settings.new(workspace).policy })
    end

    # surface: compose, drafts, calendar, automation, mcp or avatar (the first
    # three are sent by the browser).
    def next_slot_used(surface, workspace:, user:)
      ProductEvent.capture("next_open_slot_used", user: user, workspace: workspace, properties: { surface: surface })
    end
  end
end
