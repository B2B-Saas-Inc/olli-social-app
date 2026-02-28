# frozen_string_literal: true
module Ai
  class AnthropicService < BaseService
    API_BASE = "https://api.anthropic.com"
    MODEL = "claude-3-5-sonnet-20241022"
    API_VERSION = "2023-06-01"
    MAX_RETRIES = 3

    def initialize
      super(provider: :anthropic)
      @api_key = ENV.fetch("ANTHROPIC_API_KEY") { raise ProviderError, "ANTHROPIC_API_KEY not configured" }
    end

    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: 0.7)
      body = {
        model: MODEL,
        max_tokens: max_tokens,
        temperature: temperature,
        messages: [
          { role: "user", content: prompt }
        ]
      }
      body[:system] = system_prompt if system_prompt.present?

      response = request_with_backoff(body: body)
      extract_text(response)
    end

    def generate_json(prompt:, schema:)
      json_prompt = <<~PROMPT
        #{prompt}

        You MUST respond with valid JSON matching this schema:
        #{schema.to_json}

        Respond ONLY with the JSON object, no markdown fences or extra text.
      PROMPT

      text = generate_text(prompt: json_prompt, temperature: 0.3)
      cleaned = text.gsub(/\A```(?:json)?\s*/, "").gsub(/\s*```\z/, "").strip
      JSON.parse(cleaned)
    rescue JSON::ParserError => e
      Rails.logger.error("[AnthropicService] JSON parse failed: #{e.message}, raw: #{text}")
      raise ProviderError, "Failed to parse AI response as JSON"
    end

    private

    def request_with_backoff(body:)
      retries = 0

      begin
        response = connection.post("/v1/messages", body.to_json)

        case response.status
        when 200
          JSON.parse(response.body)
        when 429
          raise RateLimitError, "Anthropic API rate limit exceeded"
        when 400..499
          error_msg = parse_error(response)
          raise ProviderError, "Anthropic API client error (#{response.status}): #{error_msg}"
        when 500..599
          raise ProviderError, "Anthropic API server error (#{response.status})"
        else
          raise ProviderError, "Anthropic API unexpected status: #{response.status}"
        end
      rescue RateLimitError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
        retries += 1
        if retries <= MAX_RETRIES
          sleep_time = (2**retries) + rand(0.0..1.0)
          Rails.logger.warn("[AnthropicService] Retry #{retries}/#{MAX_RETRIES} after #{sleep_time.round(1)}s: #{e.message}")
          sleep(sleep_time)
          retry
        end
        raise
      end
    end

    def extract_text(response)
      content = response.dig("content")
      return "" if content.blank?

      content
        .select { |block| block["type"] == "text" }
        .map { |block| block["text"] }
        .join("")
    end

    def parse_error(response)
      parsed = JSON.parse(response.body)
      parsed.dig("error", "message") || response.body
    rescue JSON::ParserError
      response.body
    end

    def connection
      @connection ||= Faraday.new(url: API_BASE) do |f|
        f.headers["x-api-key"] = @api_key
        f.headers["anthropic-version"] = API_VERSION
        f.headers["Content-Type"] = "application/json"
        f.options.timeout = 60
        f.options.open_timeout = 10
        f.adapter Faraday.default_adapter
      end
    end
  end
end
