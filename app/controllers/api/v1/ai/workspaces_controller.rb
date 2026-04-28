# frozen_string_literal: true

# Controller: Ai::WorkspacesController
# Handles AI content generation, improvement, and analysis.
# Authorized via workspace membership.
module Api
  module V1
    module Ai
      class WorkspacesController < BaseController
        before_action :set_current_workspace
        before_action :rate_limit_ai!

        # Skip policy_scope - AI actions are not standard resource listings
        skip_after_action :verify_policy_scoped

        # POST /api/v1/workspaces/:workspace_id/ai/generate
        def generate
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.generate_post(
            platform: ai_params[:platform], topic: ai_params[:topic],
            tone: ai_params[:tone] || "professional", length: ai_params[:length] || "medium",
            workspace: current_workspace, user: current_user
          )
          render json: { content: result[:content], tokens_used: result[:tokens_used] }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/improve
        def improve
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.improve_post(
            content: ai_params[:content], instructions: ai_params[:instructions],
            workspace: current_workspace, user: current_user
          )
          render json: { content: result[:content], tokens_used: result[:tokens_used] }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/variations
        def variations
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.generate_variations(
            content: ai_params[:content], count: ai_params[:count] || 3,
            workspace: current_workspace, user: current_user
          )
          render json: { variations: result[:variations], tokens_used: result[:tokens_used] }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/hashtags
        def hashtags
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.suggest_hashtags(
            content: ai_params[:content], workspace: current_workspace, user: current_user
          )
          render json: { hashtags: result[:hashtags], tokens_used: result[:tokens_used] }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/analyze
        def analyze
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.analyze_post(
            content: ai_params[:content], workspace: current_workspace, user: current_user
          )
          render json: { analysis: result[:analysis], tokens_used: result[:tokens_used] }
        end

        # GET /api/v1/workspaces/:workspace_id/ai/usage
        def usage
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          logs = current_workspace.ai_usage_logs.this_month
          render json: {
            data: { total_requests: logs.count, total_tokens: logs.sum("input_tokens + output_tokens"),
                    total_cost_cents: logs.sum(:cost_cents) }
          }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/campaign_generate
        def campaign_generate
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.generate_campaign_content(
            campaign: current_workspace.campaigns.find(params[:campaign_id]),
            workspace: current_workspace, user: current_user
          )
          render json: { content: result[:content], tokens_used: result[:tokens_used] }
        end

        private

        def content_service
          @content_service ||= ::Ai::ContentService.new
        end

        def ai_params
          params.permit(:platform, :topic, :tone, :length, :content, :instructions, :count, :article_url, :campaign_id)
        end

        def rate_limit_ai!
          # AI rate limiting handled by Rack::Attack
        end
      end
    end
  end
end
