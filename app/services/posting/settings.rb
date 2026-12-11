# frozen_string_literal: true

module Posting
  # The rules across all posting windows (spec 8.3, 11.7), kept in
  # workspaces.settings["posting"].
  class Settings
    SCOPES = %w[account workspace].freeze
    POLICIES = %w[warn admins_only block].freeze
    DEFAULTS = { "min_gap_minutes" => 45, "min_gap_scope" => "account", "outside_window_policy" => "warn" }.freeze
    KEYS = DEFAULTS.keys.freeze

    class Invalid < StandardError; end

    def initialize(workspace)
      @workspace = workspace
    end

    def to_h
      stored = (@workspace.settings || {})["posting"]
      DEFAULTS.merge(stored.is_a?(Hash) ? stored.slice(*KEYS) : {})
    end

    def min_gap_minutes = to_h["min_gap_minutes"].to_i
    def min_gap_scope = to_h["min_gap_scope"]
    def policy = to_h["outside_window_policy"]

    # Changes only the keys given. Raises Invalid for an unknown value.
    def update!(changes)
      changes = changes.to_h.stringify_keys.slice(*KEYS)
      raise Invalid, "Give min_gap_minutes, min_gap_scope or outside_window_policy." if changes.empty?

      if changes.key?("min_gap_minutes")
        gap = Integer(changes["min_gap_minutes"].to_s, exception: false)
        raise Invalid, "The minimum gap must be between 0 and 720 minutes." unless gap&.between?(0, 720)

        changes["min_gap_minutes"] = gap
      end
      if changes.key?("min_gap_scope") && SCOPES.exclude?(changes["min_gap_scope"])
        raise Invalid, "Count the gap on the same account (account) or across the workspace (workspace)."
      end
      if changes.key?("outside_window_policy") && POLICIES.exclude?(changes["outside_window_policy"])
        raise Invalid, "Outside a window, choose warn, admins_only or block."
      end

      settings = (@workspace.settings || {}).deep_dup
      settings["posting"] = to_h.merge(changes)
      @workspace.update!(settings: settings)
      to_h
    end
  end
end
