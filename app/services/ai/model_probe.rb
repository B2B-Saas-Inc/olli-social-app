# frozen_string_literal: true

module Ai
  # Ai::ModelProbe - asks a provider whether it serves a model id.
  #
  # Used when an admin saves a model that is not in Ai::ModelCatalog, so a new
  # release can be selected without a code change while a retired or mistyped
  # id is still refused before it is persisted. It reads the provider's
  # single-model endpoint, which is free and does not spend tokens.
  #
  # Returns a Result whose status is:
  #   :ok           the provider serves the model
  #   :not_found    the provider answered and does not serve it
  #   :unverifiable no answer we can trust (no key, timeout, 401/403/5xx)
  module ModelProbe
    Result = Struct.new(:status, :message, keyword_init: true) do
      def ok? = status == :ok
      def not_found? = status == :not_found
    end

    TIMEOUT_SECONDS = 8

    module_function

    # @param provider [String, Symbol]
    # @param model [String] must already satisfy ModelCatalog.well_formed?
    # @return [Result]
    def call(provider:, model:)
      provider = provider.to_s
      return unverifiable("#{provider} is not a supported provider.") unless Ai::ModelCatalog.provider_supported?(provider)
      return not_found("#{model.inspect} is not a valid #{provider} model id.") unless Ai::ModelCatalog.well_formed?(provider: provider, model: model)

      key = api_key(provider)
      return unverifiable("No API key is configured for #{provider}, so #{model} could not be checked.") if key.blank?

      response = connection(provider, key).get(path(provider, model))
      interpret(provider, model, response)
    rescue Faraday::Error => e
      unverifiable("Could not reach #{provider} to check #{model} (#{e.class.name.demodulize}).")
    end

    def interpret(provider, model, response)
      case response.status
      when 200
        return not_found("#{provider} lists #{model} but does not offer it for text generation.") unless generates_text?(provider, response)

        Result.new(status: :ok)
      when 404
        not_found("#{provider} does not serve a model named #{model}.")
      else
        unverifiable("#{provider} answered #{response.status} when checking #{model}.")
      end
    end

    def generates_text?(provider, response)
      return true unless provider == "gemini"

      Array(JSON.parse(response.body)["supportedGenerationMethods"]).include?("generateContent")
    rescue JSON::ParserError
      false
    end

    def path(provider, model)
      case provider
      when "gemini" then "/v1beta/models/#{model}"
      else "/v1/models/#{model}"
      end
    end

    def api_key(provider)
      case provider
      when "gemini" then ENV["GOOGLE_GEMINI_API_KEY"].presence || ENV["GEMINI_API_KEY"].presence
      when "anthropic" then ENV["ANTHROPIC_API_KEY"].presence
      when "openai" then ENV["OPENAI_API_KEY"].presence
      end
    end

    def connection(provider, key)
      url, headers = case provider
                     when "gemini" then ["https://generativelanguage.googleapis.com", { "x-goog-api-key" => key }]
                     when "anthropic" then ["https://api.anthropic.com", { "x-api-key" => key, "anthropic-version" => "2023-06-01" }]
                     else ["https://api.openai.com", { "Authorization" => "Bearer #{key}" }]
                     end

      Faraday.new(url: url, headers: headers, request: { timeout: TIMEOUT_SECONDS, open_timeout: TIMEOUT_SECONDS })
    end

    def not_found(message) = Result.new(status: :not_found, message: message)
    def unverifiable(message) = Result.new(status: :unverifiable, message: message)
  end
end
