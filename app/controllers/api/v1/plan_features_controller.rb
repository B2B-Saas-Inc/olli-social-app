# frozen_string_literal: true

module Api
  module V1
    class PlanFeaturesController < BaseController
      # Plan features must be accessible without an active subscription
      # so the frontend can display upgrade prompts and current plan info.
      skip_before_action :enforce_active_subscription

      MODULE_FLAGS = %w[
        amplify analytics api_access incentives influencers
        leaderboard prospecting referrals social_inbox
      ].freeze

      # GET /api/v1/workspaces/:workspace_id/plan_features
      def show
        service = PlanFeatureService.new(current_workspace)
        raw_features = service.features

        all_flags = FeatureFlagService.flags_for(workspace: current_workspace, user: current_user)
        flags = MODULE_FLAGS.each_with_object({}) do |flag, hash|
          hash[flag] = all_flags.fetch(flag, false)
        end

        render json: {
          data: {
            plan: service.current_plan_slug,
            features: {
              ai_content_generation: raw_features[:ai_content_generation] == true,
              avatar_chat: raw_features[:avatar_chat] == true,
              pixel_tracking: raw_features[:pixel_tracking] == true,
              linkedin_messaging: raw_features[:linkedin_messaging] == true,
              api_access: raw_features[:api_access] == true,
              advanced_analytics: raw_features.fetch(:advanced_analytics, false) == true,
              bulk_operations: raw_features.fetch(:bulk_operations, false) == true,
              custom_integrations: raw_features.fetch(:custom_integrations, false) == true,
              priority_support: raw_features.fetch(:priority_support, false) == true,
              max_members: raw_features[:max_members],
              max_ai_tokens_per_month: raw_features[:max_ai_tokens_per_month],
              max_campaigns: raw_features[:max_campaigns]
            },
            usage: service.usage_summary,
            flags: flags
          }
        }
      end
    end
  end
end
