# frozen_string_literal: true
module Ai
  class AnthropicService < BaseService
    API_BASE = "https://api.anthropic.com"
    API_VERSION = "2023-06-01"
    MAX_RETRIES = 3

    def initialize
      super(provider: :anthropic)
      @api_key = ENV.fetch("ANTHROPIC_API_KEY") { raise ProviderError, "ANTHROPIC_API_KEY not configured" }
    end

    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: 0.7)
      messages = [{ role: "user", content: prompt }]

      body = {
        model: config[:model],
        max_tokens: max_tokens,
        temperature: temperature,
        messages: messages
      }
      body[:system] = system_prompt if system_prompt.present?

      response = request_with_backoff(body: body)
      text = extract_text(response)

      input_messages = messages.dup
      input_messages.unshift({ role: "system", content: system_prompt }) if system_prompt.present?

      {
        content: text,
        input_tokens: response.dig("usage", "input_tokens"),
        output_tokens: response.dig("usage", "output_tokens"),
        input_messages: input_messages,
        output_content: text
      }
    end

    def generate_json(prompt:, schema:)
      json_prompt = <<~PROMPT
        #{prompt}

        You MUST respond with valid JSON matching this schema:
        #{schema.to_json}

        CRITICAL: Your entire response must be ONLY valid JSON. No text before or after. No markdown fences.
      PROMPT

      result = generate_text(prompt: json_prompt, temperature: 0.3, max_tokens: 4096)
      text = result[:content]
      parse_json_response(text)
    rescue JSON::ParserError => e
      Rails.logger.warn("[AnthropicService] JSON parse failed, retrying: #{e.message}")
      retry_prompt = "Your previous response was not valid JSON. Convert this content into the requested JSON format:\n\n#{text}\n\nSchema: #{schema.to_json}\n\nRespond with ONLY valid JSON."
      retry_result = generate_text(prompt: retry_prompt, temperature: 0.1, max_tokens: 4096)
      retry_text = retry_result[:content]
      begin
        parse_json_response(retry_text)
      rescue JSON::ParserError => e2
        Rails.logger.error("[AnthropicService] JSON retry also failed: #{e2.message}")
        raise ProviderError, "Failed to parse AI response as JSON"
      end
    end

    private

    def parse_json_response(text)
      cleaned = text.gsub(/```(?:json)?\s*/m, "").gsub(/```\s*/m, "").strip
      return JSON.parse(cleaned) if cleaned.start_with?("{", "[")

      json_match = cleaned.match(/(\{[\s\S]*\}|\[[\s\S]*\])/)
      raise JSON::ParserError, "No JSON found in response" unless json_match

      JSON.parse(json_match[1])
    end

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
