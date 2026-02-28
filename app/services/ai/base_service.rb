# frozen_string_literal: true
module Ai
  class BaseService
    class QuotaExceededError < StandardError; end
    class ProviderError < StandardError; end
    class RateLimitError < StandardError; end

    PROVIDER_CONFIGS = {
      gemini: {
        model: "gemini-1.5-pro",
        input_cost_per_1k: 0.125,   # cents per 1K tokens
        output_cost_per_1k: 0.375
      },
      anthropic: {
        model: "claude-3-5-sonnet-20241022",
        input_cost_per_1k: 0.3,
        output_cost_per_1k: 1.5
      }
    }.freeze

    attr_reader :provider, :config

    def initialize(provider: nil)
      @provider = (provider || ENV.fetch("AI_PROVIDER", "gemini")).to_sym
      @config = PROVIDER_CONFIGS.fetch(@provider)
    end

    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: 0.7)
      raise NotImplementedError, "Subclasses must implement #generate_text"
    end

    def generate_json(prompt:, schema:)
      raise NotImplementedError, "Subclasses must implement #generate_json"
    end

    protected

    def estimate_tokens(text)
      # Rough estimation: ~4 characters per token
      (text.to_s.length / 4.0).ceil
    end

    def estimate_cost(input_tokens:, output_tokens:)
      input_cost = (input_tokens / 1000.0) * config[:input_cost_per_1k]
      output_cost = (output_tokens / 1000.0) * config[:output_cost_per_1k]
      (input_cost + output_cost).ceil
    end

    def log_usage(user:, workspace:, feature:, input_tokens:, output_tokens:)
      cost_cents = estimate_cost(input_tokens: input_tokens, output_tokens: output_tokens)

      AiUsageLog.create!(
        user: user,
        workspace: workspace,
        model_name: config[:model],
        feature: feature,
        input_tokens: input_tokens,
        output_tokens: output_tokens,
        cost_cents: cost_cents
      )

      { input_tokens: input_tokens, output_tokens: output_tokens, cost_cents: cost_cents }
    end

    def check_quota!(workspace:, feature:)
      quota = workspace.usage_quota
      return unless quota

      if quota.quota_exceeded?(feature)
        raise QuotaExceededError, "AI usage quota exceeded for feature: #{feature}. Please upgrade your plan."
      end
    end

    def provider_service
      @provider_service ||= case provider
                            when :gemini
                              Ai::GeminiService.new
                            when :anthropic
                              Ai::AnthropicService.new
                            else
                              raise ProviderError, "Unknown AI provider: #{provider}"
                            end
    end

    def fallback_provider_service
      @fallback_provider_service ||= case provider
                                     when :gemini
                                       Ai::AnthropicService.new
                                     when :anthropic
                                       Ai::GeminiService.new
                                     else
                                       nil
                                     end
    end

    def with_fallback(&block)
      block.call(provider_service)
    rescue ProviderError, RateLimitError, Faraday::Error => e
      Rails.logger.warn("[AI] Primary provider #{provider} failed: #{e.message}. Trying fallback.")
      fallback = fallback_provider_service
      raise e unless fallback

      block.call(fallback)
    end
  end
end
