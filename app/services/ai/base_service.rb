# frozen_string_literal: true

# Service: Ai::BaseService
# Base class for all AI service providers (Gemini, Anthropic).
# Provides shared configuration, usage logging, quota checking,
# fallback routing, and cost estimation.
module Ai
  class BaseService
    class QuotaExceededError < StandardError; end
    class ProviderError < StandardError; end
    class RateLimitError < StandardError; end

    # Cost configuration per provider/model (cents per 1K tokens)
    PROVIDER_CONFIGS = {
      gemini: {
        model: "gemini-2.0-flash",
        input_cost_per_1k: 0.125,
        output_cost_per_1k: 0.375
      },
      anthropic: {
        model: "claude-3-5-sonnet-20241022",
        input_cost_per_1k: 0.3,
        output_cost_per_1k: 1.5
      }
    }.freeze

    attr_reader :provider, :config

    # Initializes the service with the specified or resolved AI provider.
    def initialize(provider: nil, config_prefix: nil)
      @config_prefix = config_prefix
      @provider = (provider || resolved_provider).to_sym
      @config = PROVIDER_CONFIGS.fetch(@provider).merge(model: resolved_model(@provider))
    end

    # Generates text from a prompt. Must be implemented by subclasses.
    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: 0.7)
      raise NotImplementedError, "Subclasses must implement #generate_text"
    end

    # Generates structured JSON from a prompt and schema. Must be implemented by subclasses.
    def generate_json(prompt:, schema:)
      raise NotImplementedError, "Subclasses must implement #generate_json"
    end

    # Returns the provider-specific service instance for making API calls.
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

    # Executes a block with automatic fallback to the alternate provider on failure.
    def with_fallback(&block)
      block.call(provider_service)
    rescue ProviderError, RateLimitError, Faraday::Error => e
      Rails.logger.warn("[AI] Primary provider #{provider} failed: #{e.message}. Trying fallback.")
      fallback = fallback_provider_service
      raise e unless fallback

      block.call(fallback)
    end

    # Logs AI usage to the database and sends a $ai_generation event to PostHog.
    # The PostHog event is dispatched via a background job (PosthogEventJob) to
    # avoid blocking the AI response with a synchronous HTTP call.
    #
    # Previously, this method made a synchronous Faraday POST to PostHog inline,
    # adding 50-500ms of latency to every AI request. Now the event is enqueued
    # via Solid Queue and processed asynchronously.
    def log_usage(user:, workspace:, feature:, input_tokens:, output_tokens:, latency_ms: nil, input_messages: nil, output_content: nil, trace_id: nil)
      cost_cents = estimate_cost(input_tokens: input_tokens, output_tokens: output_tokens)

      # Persist usage record to the database (synchronous - needed for quota tracking)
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

        posthog_breaker = Rails.application.config.circuit_breakers[:posthog]
        posthog_breaker.call do
        conn = Faraday.new(url: PosthogService::HOST) do |f|
          f.request :json
          f.adapter Faraday.default_adapter
          f.options.timeout = 5
          f.options.open_timeout = 3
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
        end # posthog_breaker.call
      rescue CircuitBreaker::CircuitOpenError
        Rails.logger.debug("[AI] PostHog circuit breaker open -- skipping $ai_generation event")
      rescue StandardError => e
        Rails.logger.warn("[AI] Failed to send $ai_generation to PostHog: #{e.message}")
      end
      # Build PostHog $ai_generation event properties
      properties = build_posthog_properties(
        feature: feature,
        workspace: workspace,
        input_tokens: input_tokens,
        output_tokens: output_tokens,
        latency_ms: latency_ms,
        trace_id: trace_id,
        cost_cents: cost_cents,
        input_messages: input_messages,
        output_content: output_content
      )

      # Dispatch PostHog event asynchronously via background job.
      # This eliminates the 50-500ms synchronous HTTP call that previously
      # blocked every AI generation response.
      PosthogEventJob.perform_later(
        distinct_id: user.id.to_s,
        event: "$ai_generation",
        properties: properties,
        timestamp: Time.current.iso8601
      )

      { input_tokens: input_tokens, output_tokens: output_tokens, cost_cents: cost_cents }
    end

    # Checks whether the workspace has exceeded its AI usage quota for the given feature.
    # Raises QuotaExceededError if the limit has been reached.
    def check_quota!(workspace:, feature:)
      quota = workspace.usage_quota
      return unless quota

      if quota.quota_exceeded?(feature)
        raise QuotaExceededError, "AI usage quota exceeded for feature: #{feature}. Please upgrade your plan."
      end
    end

    protected

    # Estimates token count from text length (rough approximation: 1 token per 4 chars).
    def estimate_tokens(text)
      (text.to_s.length / 4.0).ceil
    end

    # Calculates the cost in cents based on token counts and provider pricing.
    def estimate_cost(input_tokens:, output_tokens:)
      input_cost = (input_tokens / 1000.0) * config[:input_cost_per_1k]
      output_cost = (output_tokens / 1000.0) * config[:output_cost_per_1k]
      (input_cost + output_cost).ceil
    end

    private

    # Builds the properties hash for the PostHog $ai_generation event.
    # Follows PostHog's LLM observability schema.
    def build_posthog_properties(feature:, workspace:, input_tokens:, output_tokens:, latency_ms:, trace_id:, cost_cents:, input_messages:, output_content:)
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

      # Include input/output content if provided (for LLM observability traces)
      properties["$ai_input"] = input_messages if input_messages.present?
      if output_content.present?
        properties["$ai_output_choices"] = [{ "role" => "assistant", "content" => output_content }]
      end

      properties
    end

    # Returns the fallback provider service (opposite of the primary).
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

    # Resolves the configured AI provider from cache or environment.
    def resolved_provider
      if @config_prefix
        cached = Rails.cache.read("ai_config:#{@config_prefix}_provider")
        return cached.to_sym if cached.present?
      end
      (Rails.cache.read("ai_config:primary_provider") || ENV.fetch("AI_PROVIDER", "gemini")).to_sym
    end

    # Resolves the model name for a given provider from cache or defaults.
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
