# frozen_string_literal: true

# Controller: PlanFeaturesController
# Returns plan features and limits for the current workspace.
# Accessible without active subscription so frontend can show upgrade prompts.
module Api
  module V1
    class PlanFeaturesController < BaseController
      skip_before_action :enforce_active_subscription

      # Skip policy_scope - this is a singleton show endpoint
      skip_after_action :verify_policy_scoped

      MODULE_FLAGS = %w[
        amplify analytics api_access incentives influencers
        leaderboard partnerships prospecting referrals social_inbox company_social_inbox studio link_in_bio feed
        posting_windows automations comment_campaigns goals ai-agents
      ].freeze

      # GET /api/v1/workspaces/:workspace_id/plan_features
      # Returns feature flags and plan limits for the workspace.
      def show
        authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
        service = PlanFeatureService.new(current_workspace)
        raw_features = service.features

        all_flags = FeatureFlagService.flags_for(workspace: current_workspace, user: current_user)
        module_flags = all_flags.select { |k, _| MODULE_FLAGS.include?(k.to_s) }

        render json: {
          data: {
            plan: service.plan_slug,
            features: raw_features,
            usage: service.usage_summary,
            flags: module_flags,
            # Legacy field names kept for backward compatibility
            module_flags: module_flags,
            plan_name: service.plan_name,
            plan_slug: service.plan_slug
          }
        }
      end
    end
  end
end
