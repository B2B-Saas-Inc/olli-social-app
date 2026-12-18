# frozen_string_literal: true

# Fetches managed prompts from PostHog, pinned to a label, so saving a prompt in
# PostHog and releasing it to the app are separate steps.
# Falls back to the admin's saved prompt, then the code default.
#
# Requires:
#   POSTHOG_PERSONAL_API_KEY (phx_...) with the llm_prompt:read scope
#   POSTHOG_API_KEY (phc_...) of the project that holds the prompts
#   POSTHOG_APP_HOST — defaults to https://us.posthog.com (NOT the ingestion host)
#   POSTHOG_PROMPT_LABEL — defaults to "production"
class PosthogPromptsService
  DEFAULT_CACHE_TTL = 5.minutes
  # A failed lookup is remembered briefly so an outage does not slow every request.
  FAILURE_CACHE_TTL = 1.minute

  class << self
    def configured?
      ENV["POSTHOG_PERSONAL_API_KEY"].present? && ENV["POSTHOG_API_KEY"].present?
    end

    # @return [String] the prompt template, or +fallback+
    def get(name, fallback: nil, version: nil)
      fetch(name, version: version)&.fetch("template") || fallback
    end

    # The released PostHog template, linked to the current AI trace so its
    # generations carry the prompt name and version.
    #
    # @return [String, nil]
    def managed(name)
      prompt = Agents::PromptGate.serve(name, fetch(name)) { |version| fetch(name, version: version) }
      return unless prompt

      Ai::Observability.current&.prompt = { name: name, version: prompt["version"] }
      prompt["template"]
    end

    # The labelled version as PostHog has it, before Agents::PromptGate.
    #
    # @return [Hash, nil] { "template" => String, "version" => Integer }
    def released(name)
      fetch(name)
    end

    # One version by number.
    #
    # @return [Hash, nil] { "template" => String, "version" => Integer }
    def version(name, number)
      fetch(name, version: number)
    end

    # Substitutes {{variable}} placeholders.
    def compile(template, variables = {})
      return template if template.blank? || variables.empty?

      variables.reduce(template) do |result, (key, value)|
        # Block form: values may contain backslashes that must stay literal.
        result.gsub("{{#{key}}}") { value.to_s }
      end
    end

    # The primary method AI services call.
    #
    # @param name [String] prompt key (matches PROMPT_KEYS in AiConfigController)
    # @param default [String] hardcoded default if nothing else is available
    # @param variables [Hash] template variables for compilation
    # @return [String] the resolved, compiled prompt
    def resolve(name, default:, variables: {})
      template = managed(name) || Rails.cache.read("ai_prompt:#{name}") || default
      compile(template, variables)
    end

    private

    # @return [Hash, nil] { "template" => String, "version" => Integer }
    def fetch(name, version: nil)
      return unless configured?

      cache_key = "posthog_prompt:v2:#{name}:#{version || label}"
      cached = Rails.cache.read(cache_key)
      return cached.presence if cached

      prompt = fetch_from_api(name, version: version)
      Rails.cache.write(cache_key, prompt, expires_in: DEFAULT_CACHE_TTL)
      prompt
    rescue StandardError => e
      Rails.logger.warn("[PosthogPrompts] Failed to fetch '#{name}': #{e.message}")
      Rails.cache.write(cache_key, {}, expires_in: FAILURE_CACHE_TTL) if cache_key
      nil
    end

    def label
      ENV["POSTHOG_PROMPT_LABEL"].presence || "production"
    end

    def fetch_from_api(name, version: nil)
      conn = Faraday.new(url: ENV["POSTHOG_APP_HOST"].presence || "https://us.posthog.com") do |f|
        f.adapter Faraday.default_adapter
        f.options.timeout = 4
        f.options.open_timeout = 2
      end

      response = conn.get("/api/environments/@current/llm_prompts/name/#{ERB::Util.url_encode(name)}/") do |req|
        req.params["token"] = ENV.fetch("POSTHOG_API_KEY")
        version ? req.params["version"] = version : req.params["label"] = label
        req.headers["Authorization"] = "Bearer #{ENV.fetch("POSTHOG_PERSONAL_API_KEY")}"
      end

      raise "PostHog API returned #{response.status}: #{response.body.to_s.truncate(200)}" unless response.success?

      parsed = JSON.parse(response.body)
      raise "PostHog API returned no prompt text" unless parsed["prompt"].is_a?(String)

      { "template" => parsed["prompt"], "version" => parsed["version"] }
    end
  end
end
