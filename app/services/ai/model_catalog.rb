# frozen_string_literal: true

module Ai
  # Ai::ModelCatalog - Single source of truth for AI provider/model identifiers
  # the application is willing to call.
  #
  # The Anthropic and Gemini /v1/models endpoints sometimes expose preview
  # aliases (e.g. "claude-opus-4-7") that look like valid model ids but reject
  # inference requests at runtime. Letting admins save those into the AI
  # config cache caused production 503s because both primary and fallback
  # paths ended up routed at non-callable model ids.
  #
  # This catalog is the curated allowlist of models known to accept inference
  # requests with our authentication. Server-side validation in
  # Api::V1::Admin::AiConfigController#update checks against it; the frontend
  # also falls back to it when the live /v1/models call returns nothing.
  #
  # Update this list when adopting a new model. Tests guard against typos.
  module ModelCatalog
    # Provider symbols mapped to their list of allowed inference model ids.
    # Order matters: the first entry of each list is treated as the recommended
    # default for that provider.
    MODELS = {
      gemini: %w[
        gemini-2.0-flash
        gemini-2.0-flash-lite
        gemini-2.5-flash
        gemini-2.5-pro
      ].freeze,
      anthropic: %w[
        claude-sonnet-4-20250514
        claude-opus-4-20250514
        claude-3-5-sonnet-20241022
        claude-3-5-haiku-20241022
      ].freeze,
      openai: %w[
        gpt-4o
        gpt-4o-mini
        gpt-4.1
        gpt-4.1-mini
      ].freeze
    }.freeze

    PROVIDERS = MODELS.keys.map(&:to_s).freeze

    module_function

    # Recommended default model for a provider.
    #
    # @param provider [String, Symbol]
    # @return [String, nil]
    def default_model(provider)
      MODELS[provider.to_sym]&.first
    end

    # Returns true if (provider, model) pair is in the allowlist.
    #
    # @param provider [String, Symbol]
    # @param model [String]
    # @return [Boolean]
    def allowed?(provider:, model:)
      list = MODELS[provider.to_sym]
      return false if list.nil?
      return false if model.to_s.strip.empty?

      list.include?(model.to_s)
    end

    # Returns true if the provider is supported.
    #
    # @param provider [String, Symbol]
    # @return [Boolean]
    def provider_supported?(provider)
      return false if provider.nil?

      MODELS.key?(provider.to_sym)
    end

    # Returns the catalog as a serializable hash.
    #
    # @return [Hash{String => Array<String>}]
    def as_json
      MODELS.transform_keys(&:to_s).transform_values(&:dup)
    end
  end
end
