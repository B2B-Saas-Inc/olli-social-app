# frozen_string_literal: true

module Api
  module V1
    class PlanFeaturesController < BaseController
      # GET /api/v1/workspaces/:workspace_id/plan_features
      def show
        service = PlanFeatureService.new(current_workspace)
        raw_features = service.features

        render json: {
          data: {
            plan: service.current_plan_slug,
            features: {
              ai_content_generation: raw_features[:ai_content_generation] == true,
              avatar_chat: raw_features[:avatar_chat] == true,
              pixel_tracking: raw_features[:pixel_tracking] == true,
              linkedin_messaging: raw_features[:linkedin_messaging] == true,
              advanced_analytics: raw_features.fetch(:advanced_analytics, false) == true,
              bulk_operations: raw_features.fetch(:bulk_operations, false) == true,
              custom_integrations: raw_features.fetch(:custom_integrations, false) == true,
              priority_support: raw_features.fetch(:priority_support, false) == true,
              max_members: raw_features[:max_members],
              max_ai_tokens_per_month: raw_features[:max_ai_tokens_per_month],
              max_campaigns: raw_features[:max_campaigns]
            },
            usage: service.usage_summary
          }
        }
      end
    end
  end
end
