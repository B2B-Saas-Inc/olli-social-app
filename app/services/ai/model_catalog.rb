# frozen_string_literal: true

module Ai
  # Ai::ModelCatalog - Single source of truth for AI provider/model identifiers
  # the application is willing to call.
  #
  # A provider's /v1/models endpoint lists every model the key can see, but
  # being listed does not mean a model accepts the requests this app sends:
  # retired ids return 404, and newer Claude models reject parameters the
  # older ones took (see AnthropicService#generation_params). Letting admins
  # save such an id into the AI config cache caused production 503s because
  # both primary and fallback paths ended up routed at non-callable models.
  #
  # This catalog is the curated allowlist of models the provider currently
  # serves and that our request code is written for. Server-side validation in
  # Api::V1::Admin::AiConfigController#update checks against it; the frontend
  # also falls back to it when the live /v1/models call returns nothing.
  #
  # Before adding an id, check the provider's model and deprecation pages and
  # that the request shape in the matching service still suits it. Remove an
  # id once the provider stops serving it.
  #   Anthropic: https://platform.claude.com/docs/en/about-claude/model-deprecations
  #   Gemini:    https://aistudio.google.com/docs/deprecations
  #   OpenAI:    https://developers.openai.com/api/docs/deprecations
  module ModelCatalog
    # Provider symbols mapped to their list of allowed inference model ids.
    # Order matters: the first entry of each list is the default for that
    # provider, used by Ai::BaseService and the avatar when nothing is
    # configured. Keep the default on a model that needs no request changes.
    MODELS = {
      # gemini-2.5-flash and gemini-2.5-pro still answer, but Google routes
      # them to gemini-3.5-flash-lite and gemini-3.8-flash from 2026-12-01.
      gemini: %w[
        gemini-3.6-flash
        gemini-3.8-flash
        gemini-3.5-flash-lite
        gemini-3.1-flash-lite
        gemini-4-carbon
        gemini-4-neon
        gemini-4-hydrogen
        gemini-4-argon
        gemini-2.5-flash-lite
        gemini-2.5-flash
        gemini-2.5-pro
      ].freeze,
      # Mythos models are left out: Anthropic serves them only to verified
      # organizations.
      anthropic: %w[
        claude-sonnet-4-6
        claude-sonnet-5-5
        claude-sonnet-5
        claude-opus-5-5
        claude-opus-5
        claude-opus-4-8
        claude-opus-4-7
        claude-opus-4-6
        claude-haiku-5-5
        claude-haiku-4-5-20251001
        claude-fable-5-2
      ].freeze,
      # Every model here reasons before answering and must support the
      # Responses API, which is what OpenaiService calls.
      openai: %w[
        gpt-6.2-sol
        gpt-6.2-astra
        gpt-6.1-terra
        gpt-6-luna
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
