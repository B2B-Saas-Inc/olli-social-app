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

    def generate_json(prompt:, schema:, system_prompt: nil)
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

    # Records usage for quotas and billing. PostHog gets its own events from the
    # provider calls (see Ai::Observability).
    def log_usage(user:, workspace:, feature:, input_tokens:, output_tokens:)
      cost_cents = estimate_cost(input_tokens: input_tokens, output_tokens: output_tokens)

      AiUsageLog.create!(
        user: user,
        workspace: workspace,
        model_name: Ai::Observability.current&.served&.dig(:model) || config[:model],
        feature: feature,
        input_tokens: input_tokens,
        output_tokens: output_tokens,
        cost_cents: cost_cents
      )

      { input_tokens: input_tokens, output_tokens: output_tokens, cost_cents: cost_cents }
    end

    # Every AI request counts against the plan's monthly allowance, whatever
    # feature makes it.
    def check_quota!(workspace:)
      UsageEnforcementService.new(workspace).check_ai_request_quota!
    rescue UsageEnforcementService::QuotaExceededError => e
      raise QuotaExceededError, e.message
    end

    protected

    # Runs one provider request and records it as an $ai_generation, including
    # failures. Providers describe their own response shape in +describe+.
    def observe_generation(input:, max_tokens: nil, temperature: nil, tools: nil)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      elapsed = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) - started }
      request = { provider: provider, input: input, max_tokens: max_tokens, temperature: temperature, tools: tools }

      begin
        response = yield
      rescue StandardError => e
        Ai::Observability.generation(**request, model: config[:model], latency: elapsed.call, error: e,
                                                http_status: (429 if e.is_a?(RateLimitError)))
        raise
      end

      record_generation(request, response, elapsed.call)
      response
    end

    def record_generation(request, response, latency)
      described = describe(response)
      model = described.delete(:model).presence || config[:model]
      Ai::Observability.generation(**request, **described, model: model, latency: latency, http_status: 200)
    rescue StandardError => e
      Rails.logger.warn("[AI] Failed to trace generation: #{e.message}")
    end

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
