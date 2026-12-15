# frozen_string_literal: true

module ShortLinks
  # Short links on a workspace's own domain need a plan with
  # branded_short_links (Team and Custom).
  module DomainAccess
    MESSAGE = "Short links on your own domain need the Team plan. Upgrade in Billing to add one."

    class PlanRequiredError < StandardError
      def initialize(msg = MESSAGE)
        super
      end
    end

    def self.allowed?(workspace)
      workspace.present? && PlanFeatureService.new(workspace).feature_enabled?(:branded_short_links)
    end

    # @raise [PlanRequiredError] when the workspace's plan leaves branded domains out
    def self.check!(workspace)
      raise PlanRequiredError unless allowed?(workspace)
    end
  end
end
