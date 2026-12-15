# frozen_string_literal: true

module Ai
  # The plan and module checks the REST endpoints make, for avatar tools that
  # reach the same features in-process. Each method returns the result a tool
  # answers with instead of acting, or nil when the workspace may go ahead. The
  # wording is the endpoint's, so the avatar and the MCP say the same thing.
  class FeatureGate
    MODULE_DISABLED = "This feature is not enabled for this workspace."
    UPGRADE_URL = "/billing"

    # Plan features whose endpoints name their own refusal.
    PLAN_MESSAGES = {
      x_publishing: Social::XAccess::MESSAGE,
      branded_short_links: ShortLinks::DomainAccess::MESSAGE,
      pixel_tracking: "Pixel tracking requires a Team or Custom plan."
    }.freeze

    def initialize(workspace:, user:)
      @workspace = workspace
      @user = user
    end

    # As require_module: the module's flag, read the way plan_features reads it.
    def module_refusal(flag)
      return if FeatureFlagService.flags_for(workspace: @workspace, user: @user)[flag.to_s] == true

      { success: false, code: "module_disabled", error: MODULE_DISABLED }
    end

    # As require_feature and the endpoints' own plan checks.
    def plan_refusal(feature)
      plans = PlanFeatureService.new(@workspace)
      return if plans.feature_enabled?(feature)

      message = PLAN_MESSAGES.fetch(feature.to_sym) do
        "#{feature.to_s.humanize} is not available on your #{plans.current_plan_slug} plan. " \
          "Please upgrade to access this feature."
      end
      { success: false, code: "feature_not_available", feature: feature.to_s, error: message, upgrade_url: UPGRADE_URL }
    end

    # The first refusal among a module flag and a plan feature, or nil.
    def refusal(module_flag: nil, plan_feature: nil)
      (module_flag && module_refusal(module_flag)) || (plan_feature && plan_refusal(plan_feature))
    end
  end
end
