# frozen_string_literal: true
module Ai
  class BaseService
    class QuotaExceededError < StandardError; end
    class ProviderError < StandardError; end
    class RateLimitError < StandardError; end

    # Default models for each provider. Both can be overridden at runtime via
    # the admin AI config (Rails.cache: ai_config:primary_model / ai_config:fallback_model)
    # or per-call via ENV (AVATAR_GEMINI_MODEL / AVATAR_ANTHROPIC_MODEL for the avatar path).
    #
    # Anthropic note: claude-3-5-sonnet-20241022 was deprecated in 2025 and now
    # returns errors from the Anthropic API. Defaulting to claude-sonnet-4-20250514
    # to match the avatar service and keep the fallback path operational.
    PROVIDER_CONFIGS = {
      gemini: {
        model: ENV.fetch("AI_GEMINI_MODEL", "gemini-2.0-flash"),
        input_cost_per_1k: 0.125,   # cents per 1K tokens
        output_cost_per_1k: 0.375
      },
      anthropic: {
        model: ENV.fetch("AI_ANTHROPIC_MODEL", "claude-sonnet-4-20250514"),
        input_cost_per_1k: 0.3,
        output_cost_per_1k: 1.5
      }
    }.freeze

    attr_reader :provider, :config

    def initialize(provider: nil, config_prefix: nil)
      @config_prefix = config_prefix
      @provider = (provider || resolved_provider).to_sym
      @config = PROVIDER_CONFIGS.fetch(@provider).merge(model: resolved_model(@provider))
    end

    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: 0.7)
      raise NotImplementedError, "Subclasses must implement #generate_text"
    end

    def generate_json(prompt:, schema:)
      raise NotImplementedError, "Subclasses must implement #generate_json"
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

    def with_fallback(&block)
      block.call(provider_service)
    rescue ProviderError, RateLimitError, Faraday::Error => e
      Rails.logger.warn("[AI] Primary provider #{provider} failed: #{e.message}. Trying fallback.")
      fallback = fallback_provider_service
      raise e unless fallback

      block.call(fallback)
    end

    def log_usage(user:, workspace:, feature:, input_tokens:, output_tokens:, latency_ms: nil, input_messages: nil, output_content: nil, trace_id: nil)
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

      # Send $ai_generation event to PostHog for LLM analytics (inline, not via job)
      begin
        properties = {
          "$ai_provider" => provider.to_s,
          "$ai_model" => config[:model],
          "$ai_input_tokens" => input_tokens,
          "$ai_output_tokens" => output_tokens,
          "$ai_latency" => latency_ms ? (latency_ms / 1000.0).round(3) : nil,
          "$ai_trace_id" => trace_id || SecureRandom.uuid,
          "feature" => feature,
          "workspace_id" => workspace.id,
          "cost_cents" => cost_cents,
          "$lib" => "olli-rails"
        }

        properties["$ai_input"] = input_messages if input_messages.present?
        if output_content.present?
          properties["$ai_output_choices"] = [{ "role" => "assistant", "content" => output_content }]
        end

        conn = Faraday.new(url: PosthogService::HOST) do |f|
          f.request :json
          f.adapter Faraday.default_adapter
          f.options.timeout = 5
        end
        conn.post("/capture/") do |req|
          req.headers["Content-Type"] = "application/json"
          req.body = {
            api_key: PosthogService::API_KEY,
            event: "$ai_generation",
            distinct_id: user.id.to_s,
            timestamp: Time.current.iso8601,
            properties: properties
          }.to_json
        end
      rescue StandardError => e
        Rails.logger.warn("[AI] Failed to send $ai_generation to PostHog: #{e.message}")
      end

      { input_tokens: input_tokens, output_tokens: output_tokens, cost_cents: cost_cents }
    end

    def check_quota!(workspace:, feature:)
      quota = workspace.usage_quota
      return unless quota

      if quota.quota_exceeded?(feature)
        raise QuotaExceededError, "AI usage quota exceeded for feature: #{feature}. Please upgrade your plan."
      end
    end

    protected

    def estimate_tokens(text)
      (text.to_s.length / 4.0).ceil
    end

    def estimate_cost(input_tokens:, output_tokens:)
      input_cost = (input_tokens / 1000.0) * config[:input_cost_per_1k]
      output_cost = (output_tokens / 1000.0) * config[:output_cost_per_1k]
      (input_cost + output_cost).ceil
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

    def resolved_provider
      if @config_prefix
        cached = Rails.cache.read("ai_config:#{@config_prefix}_provider")
        return cached.to_sym if cached.present?
      end
      (Rails.cache.read("ai_config:primary_provider") || ENV.fetch("AI_PROVIDER", "gemini")).to_sym
    end

    def resolved_model(provider_sym)
      if @config_prefix
        cached = Rails.cache.read("ai_config:#{@config_prefix}_model")
        return cached if cached.present?
      end
      cache_key = provider_sym == resolved_provider ? "ai_config:primary_model" : "ai_config:fallback_model"
      Rails.cache.read(cache_key) || PROVIDER_CONFIGS.dig(provider_sym, :model)
    end
  end
end
