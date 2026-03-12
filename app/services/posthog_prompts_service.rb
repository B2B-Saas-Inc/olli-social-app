# frozen_string_literal: true

# Fetches versioned prompts from PostHog's Prompts API.
# Falls back to local defaults when PostHog is unavailable or not configured.
#
# Requires:
#   POSTHOG_PERSONAL_API_KEY (phx_...) — for authenticated API access
#   POSTHOG_PROJECT_ID — your PostHog project/environment ID
#   POSTHOG_APP_HOST — defaults to https://us.posthog.com (NOT the ingestion host)
class PosthogPromptsService
  PERSONAL_API_KEY = ENV["POSTHOG_PERSONAL_API_KEY"].freeze
  PROJECT_ID = ENV["POSTHOG_PROJECT_ID"].freeze
  APP_HOST = ENV.fetch("POSTHOG_APP_HOST", "https://us.posthog.com").freeze

  # Default cache TTL: 5 minutes
  DEFAULT_CACHE_TTL = 5.minutes

  class << self
    def configured?
      PERSONAL_API_KEY.present? && PROJECT_ID.present?
    end

    # Fetch a prompt by name from PostHog, with caching and fallback.
    #
    # @param name [String] the prompt name (e.g. "system_prompt", "avatar_prompt")
    # @param fallback [String, nil] value to return if PostHog is unavailable
    # @param version [Integer, nil] specific version to fetch (nil = latest)
    # @param cache_ttl [ActiveSupport::Duration] how long to cache the result
    # @return [String] the prompt template text
    def get(name, fallback: nil, version: nil, cache_ttl: DEFAULT_CACHE_TTL)
      return fallback unless configured?

      cache_key = "posthog_prompt:#{name}:#{version || 'latest'}"

      Rails.cache.fetch(cache_key, expires_in: cache_ttl) do
        fetch_from_api(name, version: version)
      end
    rescue StandardError => e
      Rails.logger.warn("[PosthogPrompts] Failed to fetch '#{name}': #{e.message}")
      fallback
    end

    # Compile a template with variable substitution.
    # PostHog templates use {{variable}} syntax.
    #
    # @param template [String] the prompt template
    # @param variables [Hash] key-value pairs for substitution
    # @return [String] the compiled prompt
    def compile(template, variables = {})
      return template if template.blank? || variables.empty?

      result = template.dup
      variables.each do |key, value|
        result.gsub!("{{#{key}}}", value.to_s)
      end
      result
    end

    # Resolve a prompt: fetch from PostHog, fall back to Rails cache, then to default.
    # This is the primary method AI services should call.
    #
    # @param name [String] prompt key (matches PROMPT_KEYS in AiConfigController)
    # @param default [String] hardcoded default if nothing else is available
    # @param variables [Hash] template variables for compilation
    # @return [String] the resolved, compiled prompt
    def resolve(name, default:, variables: {})
      # Try PostHog first
      template = get(name, fallback: nil) if configured?

      # Fall back to Rails cache (set via admin AI config page)
      template ||= Rails.cache.read("ai_prompt:#{name}")

      # Fall back to hardcoded default
      template ||= default

      # Compile with variables
      variables.any? ? compile(template, variables) : template
    end

    private

    def fetch_from_api(name, version: nil)
      path = "/api/environments/#{PROJECT_ID}/llm_prompts/resolve/name/#{CGI.escape(name)}/"
      path += "?version=#{version}" if version

      conn = Faraday.new(url: APP_HOST) do |f|
        f.request :json
        f.adapter Faraday.default_adapter
        f.options.timeout = 10
        f.options.open_timeout = 5
      end

      response = conn.get(path) do |req|
        req.headers["Authorization"] = "Bearer #{PERSONAL_API_KEY}"
        req.headers["Content-Type"] = "application/json"
      end

      unless response.success?
        raise "PostHog API returned #{response.status}: #{response.body.to_s.truncate(200)}"
      end

      parsed = JSON.parse(response.body)
      parsed["template"] || parsed.dig("prompt", "template")
    end
  end
end
