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
    # The defaults come from Ai::ModelCatalog so they cannot drift onto a model
    # the provider has retired: a hardcoded id here keeps being called, and
    # failing, long after the catalog has dropped it.
    PROVIDER_CONFIGS = {
      gemini: {
        model: ENV.fetch("AI_GEMINI_MODEL", ModelCatalog.default_model(:gemini)),
        input_cost_per_1k: 0.125, # cents per 1K tokens
        output_cost_per_1k: 0.375
      },
      anthropic: {
        model: ENV.fetch("AI_ANTHROPIC_MODEL", ModelCatalog.default_model(:anthropic)),
        input_cost_per_1k: 0.3,
        output_cost_per_1k: 1.5
      },
      openai: {
        model: ENV.fetch("AI_OPENAI_MODEL", ModelCatalog.default_model(:openai)),
        input_cost_per_1k: 0.2,
        output_cost_per_1k: 1.0
      }
    }.freeze

    # Provider that takes over when the admin has not chosen a usable fallback.
    DEFAULT_FALLBACKS = { gemini: :anthropic, anthropic: :gemini, openai: :gemini }.freeze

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
      @provider_service ||= service_for(provider)
    end

    def with_fallback(&block)
      block.call(provider_service)
    rescue ProviderError, RateLimitError, Faraday::Error => e
      Rails.logger.warn("[AI] Primary provider #{provider} failed: #{e.message}. Trying fallback.")
      fallback = fallback_provider_service
      raise e unless fallback

      block.call(fallback)
    end

    def log_usage(user:, workspace:, feature:, input_tokens:, output_tokens:, latency_ms: nil, input_messages: nil, output_content: nil,
                  trace_id: nil)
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
        properties["$ai_output_choices"] = [{ "role" => "assistant", "content" => output_content }] if output_content.present?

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

      return unless quota.quota_exceeded?(feature)

      raise QuotaExceededError, "AI usage quota exceeded for feature: #{feature}. Please upgrade your plan."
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

    def service_for(name)
      case name
      when :gemini then Ai::GeminiService.new
      when :anthropic then Ai::AnthropicService.new
      when :openai then Ai::OpenaiService.new
      else
        raise ProviderError, "Unknown AI provider: #{name}"
      end
    end

    def fallback_provider_service
      name = fallback_provider
      @fallback_provider_service ||= name && service_for(name)
    end

    # The admin's fallback choice, unless it is missing, unknown, or the same
    # provider that just failed.
    def fallback_provider
      configured = Rails.cache.read("ai_config:fallback_provider").to_s.to_sym
      return configured if configured != provider && PROVIDER_CONFIGS.key?(configured)

      DEFAULT_FALLBACKS[provider]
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
      cached = Rails.cache.read(cache_key)
      # A saved model is only used by the provider it belongs to. The fallback
      # slot holds another provider's model whenever the provider falling back
      # is not the one the admin chose, and calling it would always fail.
      return cached if ModelCatalog.allowed?(provider: provider_sym, model: cached)

      PROVIDER_CONFIGS.dig(provider_sym, :model)
    end
  end
end
