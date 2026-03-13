# frozen_string_literal: true

module Api
  module V1
    class AiController < BaseController
      before_action :set_current_workspace
      before_action :rate_limit_ai!
      before_action :check_ai_quota!, only: [:generate, :improve, :variations, :hashtags, :analyze]

      # POST /api/v1/workspaces/:workspace_id/ai/generate
      def generate
        if ai_params[:article_url].present?
          result = article_post_service.generate_from_article(
            url: ai_params[:article_url],
            platform: ai_params[:platform],
            tone: ai_params[:tone] || "professional",
            workspace: current_workspace,
            user: current_user
          )
          return render json: { content: result[:content], tokens_used: result[:tokens_used] }
        end

        result = content_service.generate_post(
          platform: ai_params[:platform],
          topic: ai_params[:topic],
          tone: ai_params[:tone] || "professional",
          length: ai_params[:length] || "medium",
          workspace: current_workspace,
          user: current_user
        )

        render json: { content: result[:content], tokens_used: result[:tokens_used] }
      end

      # POST /api/v1/workspaces/:workspace_id/ai/improve
      def improve
        result = content_service.improve_post(
          content: ai_params[:content],
          instruction: ai_params[:instruction],
          platform: ai_params[:platform],
          workspace: current_workspace,
          user: current_user
        )

        render json: { content: result[:content] }
      end

      # POST /api/v1/workspaces/:workspace_id/ai/variations
      def variations
        results = content_service.generate_variations(
          content: ai_params[:content],
          count: (ai_params[:count] || 3).to_i,
          platform: ai_params[:platform],
          workspace: current_workspace,
          user: current_user
        )

        render json: { variations: results }
      end

      # POST /api/v1/workspaces/:workspace_id/ai/hashtags
      def hashtags
        results = content_service.generate_hashtags(
          content: ai_params[:content],
          platform: ai_params[:platform],
          workspace: current_workspace,
          user: current_user
        )

        render json: { hashtags: results }
      end

      # POST /api/v1/workspaces/:workspace_id/ai/analyze
      def analyze
        result = content_service.analyze_post(
          content: ai_params[:content],
          platform: ai_params[:platform],
          workspace: current_workspace,
          user: current_user
        )

        render json: result
      end

      # GET /api/v1/workspaces/:workspace_id/ai/usage
      def usage
        logs = current_workspace.ai_usage_logs.where(
          created_at: Time.current.beginning_of_month..Time.current.end_of_month
        )

        total_tokens = logs.sum(:input_tokens) + logs.sum(:output_tokens)
        total_cost = logs.sum(:cost_cents)

        by_feature = logs.group(:feature).sum(
          Arel.sql("input_tokens + output_tokens")
        )

        plan_service = PlanFeatureService.new(current_workspace)
        monthly_limit = plan_service.features[:max_ai_tokens_per_month]

        render json: {
          current_month_tokens: total_tokens,
          current_month_cost_cents: total_cost,
          monthly_token_limit: monthly_limit || "unlimited",
          by_feature: by_feature
        }
      end

      private

      def content_service
        @content_service ||= ::Ai::ContentGenerationService.new
      end

      def article_post_service
        @article_post_service ||= ::Ai::ArticlePostService.new
      end

      def ai_params
        params.permit(:platform, :topic, :tone, :length, :content, :instruction, :count, :article_url)
      end

      def rate_limit_ai!
        cache_key = "ai_rate_limit:#{current_workspace.id}:#{Time.current.strftime('%Y%m%d%H%M')}"
        count = Rails.cache.increment(cache_key, 1, expires_in: 1.minute)

        if count.to_i > 10
          render json: {
            error: {
              code: "rate_limited",
              message: "AI rate limit exceeded. Maximum 10 requests per minute per workspace."
            }
          }, status: :too_many_requests
        end
      end

      def check_ai_quota!
        UsageEnforcementService.new(current_workspace).check_ai_token_quota!
      rescue UsageEnforcementService::QuotaExceededError => e
        render json: {
          error: { code: "quota_exceeded", message: e.message }
        }, status: :payment_required
      end

      rescue_from "Ai::ArticlePostService::UnsafeUrlError" do |e|
        render json: { error: { code: "unsafe_url", message: e.message } }, status: :unprocessable_entity
      end

      rescue_from ::Ai::BaseService::QuotaExceededError do |e|
        render json: {
          error: { code: "quota_exceeded", message: e.message }
        }, status: :payment_required
      end

      rescue_from ::Ai::BaseService::ProviderError do |e|
        Rails.logger.error("[AI] Provider error: #{e.message}")
        render json: {
          error: { code: "ai_provider_error", message: "AI service is temporarily unavailable. Please try again." }
        }, status: :service_unavailable
      end

      rescue_from ::Ai::BaseService::RateLimitError do |e|
        Rails.logger.warn("[AI] Rate limit from provider: #{e.message}")
        render json: {
          error: { code: "ai_rate_limited", message: "AI provider rate limit reached. Please try again in a moment." }
        }, status: :too_many_requests
      end
    end
  end
end

