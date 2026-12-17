# frozen_string_literal: true

module Ai
  # OpenAI provider for the content services, called through the Responses API.
  #
  # Chat Completions is not used: OpenAI's current models restrict it (some
  # refuse function calling there, others allow it only with reasoning off),
  # while every allowlisted model supports the Responses API.
  class OpenaiService < BaseService
    API_BASE = "https://api.openai.com"
    MAX_RETRIES = 3

    # Every allowlisted OpenAI model reasons before it answers, and
    # max_output_tokens caps the reasoning and the visible reply together.
    # Low effort suits short-form writing and keeps replies inside the request
    # timeout. The headroom stops reasoning from using up the caller's limit.
    REASONING_EFFORT = "low"
    REASONING_HEADROOM_TOKENS = 8192

    def initialize
      super(provider: :openai)
      @api_key = resolve_api_key
    end

    # temperature is accepted so callers can treat every provider alike, but
    # it is not sent: OpenAI's docs do not say its reasoning models take it.
    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: nil) # rubocop:disable Lint/UnusedMethodArgument
      input_messages = [{ role: "user", content: prompt }]
      input_messages.unshift({ role: "system", content: system_prompt }) if system_prompt.present?

      body = request_body(prompt: prompt, system_prompt: system_prompt, max_tokens: max_tokens)
      response = observe_generation(input: input_messages, max_tokens: body[:max_output_tokens]) do
        request_with_backoff(body: body)
      end
      text = extract_text(response)
      ensure_reply!(response, text)
      usage = response["usage"] || {}

      {
        content: text,
        input_tokens: usage["input_tokens"],
        output_tokens: usage["output_tokens"],
        input_messages: input_messages,
        output_content: text
      }
    end

    def generate_json(prompt:, schema:, system_prompt: nil)
      json_prompt = <<~PROMPT
        #{prompt}

        You MUST respond with valid JSON matching this schema:
        #{schema.to_json}

        CRITICAL: Your entire response must be ONLY valid JSON. No text before or after. No markdown fences.
      PROMPT

      text = generate_text(prompt: json_prompt, system_prompt: system_prompt, max_tokens: 4096)[:content]
      parse_json_response(text)
    rescue JSON::ParserError => e
      Rails.logger.warn("[OpenaiService] JSON parse failed, retrying: #{e.message}")
      retry_json(text: text, schema: schema)
    end

    private

    # input_tokens includes cached input and output_tokens includes reasoning.
    def describe(response)
      usage = response["usage"] || {}
      {
        model: response["model"],
        output: [{ role: "assistant", content: extract_text(response) }],
        input_tokens: usage["input_tokens"],
        output_tokens: usage["output_tokens"],
        cache_read_tokens: usage.dig("input_tokens_details", "cached_tokens"),
        stop_reason: response.dig("incomplete_details", "reason") || response["status"]
      }
    end

    def request_body(prompt:, system_prompt:, max_tokens:)
      body = {
        model: config[:model],
        input: prompt,
        max_output_tokens: max_tokens + REASONING_HEADROOM_TOKENS,
        reasoning: { effort: REASONING_EFFORT },
        # Replies are never fetched again, so OpenAI has no need to keep them.
        # It stores responses for at least 30 days unless told not to.
        store: false
      }
      body[:instructions] = system_prompt if system_prompt.present?
      body
    end

    def retry_json(text:, schema:)
      retry_prompt = <<~PROMPT
        Your previous response was not valid JSON. Convert this content into the requested JSON format:

        #{text}

        Schema: #{schema.to_json}

        Respond with ONLY valid JSON.
      PROMPT

      parse_json_response(generate_text(prompt: retry_prompt, max_tokens: 4096)[:content])
    rescue JSON::ParserError => e
      Rails.logger.error("[OpenaiService] JSON retry also failed: #{e.message}")
      raise ProviderError, "Failed to parse AI response as JSON"
    end

    # Resolve the OpenAI API key from environment variables.
    #
    # Raises ProviderError if OPENAI_API_KEY is not set or is blank.
    def resolve_api_key
      key = ENV["OPENAI_API_KEY"].presence
      raise ProviderError, "OpenAI API key not configured. Set OPENAI_API_KEY." if key.nil?

      key
    end

    def parse_json_response(text)
      cleaned = text.gsub(/```(?:json)?\s*/m, "").gsub(/```\s*/m, "").strip
      return JSON.parse(cleaned) if cleaned.start_with?("{", "[")

      json_match = cleaned.match(/(\{[\s\S]*\}|\[[\s\S]*\])/)
      raise JSON::ParserError, "No JSON found in response" unless json_match

      JSON.parse(json_match[1])
    end

    # The reply is a list of output items. Reasoning items carry no text; the
    # visible answer is the output_text parts of the message items.
    def extract_text(response)
      Array(response["output"])
        .select { |item| item["type"] == "message" }
        .flat_map { |item| Array(item["content"]) }
        .select { |part| part["type"] == "output_text" }
        .filter_map { |part| part["text"] }
        .join
    end

    # A response can spend its whole token limit on reasoning, or be stopped
    # by a content filter, before writing anything. Raising lets the caller's
    # fallback provider answer instead of an empty post being returned.
    def ensure_reply!(response, text)
      return if text.present? || response["status"] == "completed"

      reason = response.dig("incomplete_details", "reason") || response.dig("error", "message") || response["status"]
      raise ProviderError, "OpenAI returned no text (#{reason})"
    end

    # Execute an API request with retries, timeout, and circuit breaker.
    def request_with_backoff(body:)
      retries = 0

      begin
        circuit_breaker.call { parse_response(connection.post("/v1/responses", body.to_json)) }
      rescue CircuitBreaker::CircuitOpenError => e
        raise ProviderError, e.message
      rescue RateLimitError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
        retries += 1
        raise if retries > MAX_RETRIES

        sleep_time = (2**retries) + rand(0.0..1.0)
        Rails.logger.warn("[OpenaiService] Retry #{retries}/#{MAX_RETRIES} after #{sleep_time.round(1)}s: #{e.message}")
        sleep(sleep_time)
        retry
      end
    end

    def parse_response(response)
      case response.status
      when 200
        JSON.parse(response.body)
      when 429
        raise RateLimitError, "OpenAI API rate limit exceeded"
      when 400..499
        raise ProviderError, "OpenAI API client error (#{response.status}): #{parse_error(response)}"
      when 500..599
        raise ProviderError, "OpenAI API server error (#{response.status})"
      else
        raise ProviderError, "OpenAI API unexpected status: #{response.status}"
      end
    end

    def parse_error(response)
      JSON.parse(response.body).dig("error", "message") || response.body
    rescue JSON::ParserError
      response.body
    end

    def connection
      @connection ||= Faraday.new(url: API_BASE) do |f|
        f.headers["Authorization"] = "Bearer #{@api_key}"
        f.headers["Content-Type"] = "application/json"
        f.options.timeout = 60
        f.options.open_timeout = 10
        f.adapter Faraday.default_adapter
      end
    end

    # Look up the OpenAI circuit breaker instance from the app-wide registry.
    def circuit_breaker
      Rails.application.config.circuit_breakers[:openai]
    end
  end
end
