# frozen_string_literal: true

# Controller: Ai::WorkspacesController
# Handles AI content generation, improvement, and analysis.
# Authorized via workspace membership.
#
# Response shapes are aligned with the frontend TypeScript API client
# (src/api/ai.ts). Changes here must be mirrored in the frontend types.
module Api
  module V1
    module Ai
      class WorkspacesController < BaseController
        # Largest structured context accepted by /generate with a compose prompt.
        MAX_CONTEXT_BYTES = 8 * 1024
        MAX_ARTICLE_URL_LENGTH = 2048

        before_action :rate_limit_ai!

        # Rescue known AI / provider / quota / config errors.
        # Programmer errors (NoMethodError, NameError, etc.) propagate normally
        # so they surface in error trackers and are never masked from developers.
        rescue_from ::Ai::BaseService::QuotaExceededError, with: :handle_quota_exceeded
        rescue_from ::Ai::BaseService::RateLimitError,     with: :handle_rate_limit
        rescue_from ::Ai::BaseService::ProviderError,      with: :handle_provider_error
        rescue_from Faraday::Error,                        with: :handle_network_error
        rescue_from JSON::ParserError,                     with: :handle_parse_error

        # Skip policy_scope - AI actions are not standard resource listings
        skip_after_action :verify_policy_scoped

        # POST /api/v1/workspaces/:workspace_id/ai/generate
        # Frontend: GeneratePostResult { content: string, tokens_used: number }
        def generate
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          return generate_from_compose_prompt if params[:compose_prompt_id].present?

          result = content_service.generate_post(
            platform: ai_params[:platform], topic: ai_params[:topic],
            tone: ai_params[:tone].presence || ::Ai::ContentGenerationService::DEFAULT_TONE,
            length: ai_params[:length] || "medium",
            workspace: current_workspace, user: current_user
          )
          render json: { content: result[:content], tokens_used: result[:tokens_used] }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/improve
        # Frontend: ImprovePostResult { content: string }
        def improve
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.improve_post(
            content: ai_params[:content], instruction: ai_params[:instruction],
            platform: ai_params[:platform],
            workspace: current_workspace, user: current_user
          )
          render json: { content: result[:content] }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/variations
        # Frontend: VariationsResult { variations: { content: string }[] }
        def variations
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          # Rails normalizes form/JSON params to strings; cast to Integer so the
          # service's keyword signature receives the type it expects and so
          # request specs that assert on the call arguments don't trip on
          # "3" vs 3.
          requested_count = ai_params[:count].present? ? ai_params[:count].to_i : 3
          result = content_service.generate_variations(
            content: ai_params[:content], count: requested_count,
            platform: ai_params[:platform],
            workspace: current_workspace, user: current_user
          )
          render json: { variations: result }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/hashtags
        # Frontend: HashtagsResult { hashtags: string[] }
        def hashtags
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.generate_hashtags(
            content: ai_params[:content], platform: ai_params[:platform],
            workspace: current_workspace, user: current_user
          )
          render json: { hashtags: result }
        end

        # POST /api/v1/workspaces/:workspace_id/ai/analyze
        # Frontend: AnalyzeResult { score: number, suggestions: string[], strengths: string[] }
        def analyze
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          result = content_service.analyze_post(
            content: ai_params[:content], platform: ai_params[:platform],
            workspace: current_workspace, user: current_user
          )
          render json: {
            score: result[:score],
            suggestions: result[:suggestions],
            strengths: result[:strengths]
          }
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
        # Frontend: CampaignGenerateResult { recommendations: CampaignRecommendation[], tokens_used: number }
        def campaign_generate
          authorize current_workspace, :show?, policy_class: WorkspaceMemberPolicy
          campaign = current_workspace.campaigns.find(params[:campaign_id])
          result = campaign_service.generate_for_campaign(
            campaign: campaign,
            snippet_body: ai_params[:snippet_body],
            is_dm: ActiveModel::Type::Boolean.new.cast(ai_params[:is_dm]),
            platform: ai_params[:platform],
            optional_prompt: ai_params[:prompt],
            user: current_user,
            workspace: current_workspace
          )
          render json: {
            recommendations: result[:recommendations],
            tokens_used: result[:tokens_used]
          }
        end

        private

        # The prompt must be a system one or belong to this workspace; anything
        # else answers 404 so another workspace's prompt ids are not revealed.
        def generate_from_compose_prompt
          prompt = ComposePrompt.system_prompts.or(ComposePrompt.for_workspace(current_workspace.id))
                                .find(params[:compose_prompt_id])
          context = generation_context
          return if performed?

          article_url = (params[:article_url].presence || context["article_url"]).to_s
          if article_url.length > MAX_ARTICLE_URL_LENGTH || (article_url.present? && !article_url.match?(%r{\Ahttps?://}i))
            return render_error("article_url must be an http(s) URL under #{MAX_ARTICLE_URL_LENGTH} characters", code: "invalid_article_url")
          end

          result = content_service.generate_from_prompt(
            prompt_body: compose_prompt_text(prompt), context: context, article_url: article_url,
            platform: ai_params[:platform], workspace: current_workspace, user: current_user
          )
          render json: { content: result[:content], tokens_used: result[:tokens_used] }
        end

        # The prompt's body followed by its instructions, as the web composer
        # sends them.
        def compose_prompt_text(prompt)
          [prompt.body, prompt.instructions.to_s.strip.presence].compact.join("\n\n")
        end

        # The structured context as a plain hash; renders 422 when it is not an
        # object or is larger than MAX_CONTEXT_BYTES serialized.
        def generation_context
          raw = params[:context]
          return {} if raw.nil?

          unless raw.is_a?(ActionController::Parameters)
            render_error("context must be an object", code: "invalid_context")
            return {}
          end

          context = params.permit(context: {}).to_h.fetch(:context, {})
          if context.to_json.bytesize > MAX_CONTEXT_BYTES
            render_error("context must be at most #{MAX_CONTEXT_BYTES / 1024} KB", code: "context_too_large")
            return {}
          end
          context
        end

        def content_service
          @content_service ||= ::Ai::ContentGenerationService.new
        end

        def campaign_service
          @campaign_service ||= ::Ai::CampaignGenerationService.new
        end

        def ai_params
          params.permit(
            :platform, :topic, :tone, :length,
            :content, :instruction, :count,
            :article_url, :campaign_id,
            :snippet_body, :is_dm, :prompt
          )
        end

        def rate_limit_ai!
          # AI rate limiting handled by Rack::Attack
        end

        # --- Error handlers for known operational failures ---
        # These rescue only expected AI-infrastructure errors.
        # Programmer errors (NoMethodError, ArgumentError, etc.) are NOT caught.

        def handle_quota_exceeded(exception)
          render json: { error: "ai_quota_exceeded", message: exception.message }, status: :too_many_requests
        end

        def handle_rate_limit(_exception)
          render json: { error: "ai_rate_limited", message: "AI provider rate limit reached. Please try again shortly." },
                 status: :too_many_requests
        end

        def handle_provider_error(exception)
          Rails.logger.error(
            "[AI] Provider error: #{exception.class}: #{exception.message}\n  " \
            "Backtrace:\n  #{Array(exception.backtrace).first(8).join("\n  ")}"
          )

          report_handled_ai_error(exception)

          # Surface operator-actionable upstream errors (billing, auth, quota)
          # with a clearer user message than the generic 'temporarily unavailable'.
          # Pattern matching mirrors Ai::AvatarService#classify_api_error so the
          # avatar and content paths report consistent reasons.
          message = case exception.message.to_s.downcase
                    when /credit balance is too low/, /insufficient[_ ]?(credit|funds|balance)/, /billing/, /payment/
                      "AI service is unavailable due to a billing issue with the provider. Please contact your workspace administrator."
                    when /invalid[_ ]api[_ ]key/, /authentication[_ ]?(error|failed)/, /unauthorized/, /api key not valid/
                      "AI service is unavailable due to an authentication issue. Please contact your workspace administrator."
                    when /quota/, /usage[_ ]?limit/, /resource[_ ]?exhausted/
                      "AI service quota exceeded for this period. Please contact your workspace administrator."
                    else
                      "AI service is temporarily unavailable. Please try again."
                    end
          render json: provider_error_payload("ai_provider_error", message, exception),
                 status: :service_unavailable
        end

        def handle_network_error(exception)
          Rails.logger.error("[AI] Network error: #{exception.class}: #{exception.message}")
          report_handled_ai_error(exception)
          render json: provider_error_payload("ai_network_error", "Could not reach AI service. Please try again.", exception),
                 status: :service_unavailable
        end

        # These errors are rendered here, so automatic capture never sees them.
        def report_handled_ai_error(exception)
          Rails.error.report(exception, handled: true, context: { user_id: current_user&.id, feature: "ai" })
        end

        # Includes the underlying exception class + message in non-production
        # responses so failures are debuggable from the browser network tab
        # without requiring server log access. Production responses keep the
        # generic user-facing message to avoid leaking internals.
        def provider_error_payload(code, message, exception)
          payload = { error: code, message: message }
          payload[:debug] = { exception: exception.class.name, detail: exception.message } unless Rails.env.production?
          payload
        end

        def handle_parse_error(exception)
          Rails.logger.error("[AI] JSON parse error: #{exception.message}")
          render json: { error: "ai_parse_error", message: "AI returned an invalid response. Please try again." },
                 status: :unprocessable_content
        end
      end
    end
  end
end
