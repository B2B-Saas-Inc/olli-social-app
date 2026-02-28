# frozen_string_literal: true
module Ai
  class GeminiService < BaseService
    API_BASE = "https://generativelanguage.googleapis.com/v1beta"
    MODEL = "gemini-2.0-flash"
    MAX_RETRIES = 3

    def initialize
      super(provider: :gemini)
      @api_key = ENV.fetch("GEMINI_API_KEY") { raise ProviderError, "GEMINI_API_KEY not configured" }
    end

    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: 0.7)
      contents = build_contents(prompt: prompt, system_prompt: system_prompt)

      body = {
        contents: contents,
        generationConfig: {
          maxOutputTokens: max_tokens,
          temperature: temperature
        }
      }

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
      Rails.logger.error("[GeminiService] JSON parse failed: #{e.message}, raw: #{text}")
      raise ProviderError, "Failed to parse AI response as JSON"
    end

    private

    def build_contents(prompt:, system_prompt: nil)
      parts = []

      if system_prompt.present?
        parts << { role: "user", parts: [{ text: "System instruction: #{system_prompt}" }] }
        parts << { role: "model", parts: [{ text: "Understood. I will follow those instructions." }] }
      end

      parts << { role: "user", parts: [{ text: prompt }] }
      parts
    end

    def request_with_backoff(body:)
      retries = 0

      begin
        response = connection.post(
          "/v1beta/models/#{MODEL}:generateContent",
          body.to_json,
          { "Content-Type" => "application/json" }
        )

        case response.status
        when 200
          JSON.parse(response.body)
        when 429
          raise RateLimitError, "Gemini API rate limit exceeded"
        when 400..499
          error_msg = parse_error(response)
          raise ProviderError, "Gemini API client error (#{response.status}): #{error_msg}"
        when 500..599
          raise ProviderError, "Gemini API server error (#{response.status})"
        else
          raise ProviderError, "Gemini API unexpected status: #{response.status}"
        end
      rescue RateLimitError, Faraday::TimeoutError, Faraday::ConnectionFailed => e
        retries += 1
        if retries <= MAX_RETRIES
          sleep_time = (2**retries) + rand(0.0..1.0)
          Rails.logger.warn("[GeminiService] Retry #{retries}/#{MAX_RETRIES} after #{sleep_time.round(1)}s: #{e.message}")
          sleep(sleep_time)
          retry
        end
        raise
      end
    end

    def extract_text(response)
      candidates = response.dig("candidates")
      return "" if candidates.blank?

      candidate = candidates.first
      parts = candidate.dig("content", "parts")
      return "" if parts.blank?

      parts.map { |p| p["text"] }.compact.join("")
    end

    def parse_error(response)
      parsed = JSON.parse(response.body)
      parsed.dig("error", "message") || response.body
    rescue JSON::ParserError
      response.body
    end

    def connection
      @connection ||= Faraday.new(url: API_BASE) do |f|
        f.params["key"] = @api_key
        f.options.timeout = 60
        f.options.open_timeout = 10
        f.adapter Faraday.default_adapter
      end
    end
  end
end
