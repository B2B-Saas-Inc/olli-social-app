# frozen_string_literal: true

module Social
  # Posts from workspaces whose plan does not remove it end with a line that
  # says they were sent with Olli.
  module Signoff
    TEXT = "Posted via Olli Social"
    SEPARATOR = "\n\n"

    def self.required?(workspace)
      !PlanFeatureService.new(workspace).feature_enabled?(:remove_olli_signoff)
    end

    # The text as it goes out. Added once, after any trailing blank lines.
    def self.apply(text, workspace)
      text = text.to_s
      return text if workspace.nil? || !required?(workspace)

      body = text.rstrip
      return body if body.end_with?(TEXT)

      body.empty? ? TEXT : "#{body}#{SEPARATOR}#{TEXT}"
    end

    def self.too_long_message(platform)
      "The Free plan adds \"#{TEXT}\" to every post, which makes this #{PostRules::NAMES.fetch(platform)} post " \
        "too long. Shorten it, or upgrade to the Team plan to remove the line."
    end
  end
end
