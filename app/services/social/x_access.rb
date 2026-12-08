# frozen_string_literal: true

module Social
  # X charges Olli for every API call, so only plans with x_publishing may
  # connect X accounts, post to X or read X.
  module XAccess
    MESSAGE = "X needs the Team plan. Upgrade in Billing to connect X accounts and post to X."

    class PlanRequiredError < PublishError
      def initialize(msg = MESSAGE)
        super
      end
    end

    def self.allowed?(workspace)
      workspace.present? && PlanFeatureService.new(workspace).feature_enabled?(:x_publishing)
    end

    # @raise [PlanRequiredError] when the workspace's plan leaves X out
    def self.check!(workspace)
      raise PlanRequiredError unless allowed?(workspace)
    end
  end
end
