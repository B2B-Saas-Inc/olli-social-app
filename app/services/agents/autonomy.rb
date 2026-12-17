# frozen_string_literal: true

module Agents
  # How far agents may act for a workspace without a person, from
  # settings["agents"]["autonomy"]:
  #
  # - draft_only: agents leave drafts and suggested times, nothing more.
  # - approve (default): agents may also schedule posts, which wait for a
  #   person's approval before they go out.
  #
  # Agents never publish without a person's approval. There is no setting for it.
  module Autonomy
    LEVELS = %w[draft_only approve].freeze
    DEFAULT = "approve"

    module_function

    def level(workspace)
      value = workspace.settings.to_h.dig("agents", "autonomy").to_s
      LEVELS.include?(value) ? value : DEFAULT
    end

    def may_schedule?(workspace)
      level(workspace) == "approve"
    end

    def may_publish_without_review?(_workspace)
      false
    end
  end
end
