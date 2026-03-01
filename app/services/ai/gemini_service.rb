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

    # Generate a response with function calling support.
    # Returns { content:, tool_calls:, input_tokens:, output_tokens: }
    def generate_with_tools(messages:, tools:, system_prompt: nil)
      contents = build_chat_contents(messages, system_prompt: system_prompt)
      gemini_tools = build_gemini_tools(tools)

      body = {
        contents: contents,
        generationConfig: { maxOutputTokens: 4096, temperature: 0.7 }
      }
      body[:tools] = gemini_tools if gemini_tools.any?

      # Gemini uses systemInstruction for system prompts
      if system_prompt.present?
        body[:systemInstruction] = { parts: [{ text: system_prompt }] }
      end

      response = request_with_backoff(body: body)
      parse_tool_response(response)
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

    def build_chat_contents(messages, system_prompt: nil)
      contents = []

      messages.each do |msg|
        case msg[:role]
        when "user"
          contents << { role: "user", parts: [{ text: msg[:content] }] }
        when "assistant"
          parts = []
          parts << { text: msg[:content] } if msg[:content].present?
          if msg[:tool_calls].present?
            msg[:tool_calls].each do |tc|
              parts << { functionCall: { name: tc[:name], args: tc[:input] || {} } }
            end
          end
          contents << { role: "model", parts: parts } if parts.any?
        when "tool"
          contents << {
            role: "user",
            parts: [{
              functionResponse: {
                name: msg[:tool_name],
                response: { result: msg[:content] }
              }
            }]
          }
        when "system"
          # Handled via systemInstruction in body, skip here
          next
        end
      end

      contents
    end

    def build_gemini_tools(tool_defs)
      declarations = tool_defs.map do |t|
        decl = { name: t[:name], description: t[:description] }
        if t[:parameters].present?
          decl[:parameters] = t[:parameters]
        end
        decl
      end
      [{ functionDeclarations: declarations }]
    end

    def parse_tool_response(response)
      candidates = response.dig("candidates")
      usage = response.dig("usageMetadata") || {}

      result = {
        content: nil,
        tool_calls: [],
        input_tokens: usage["promptTokenCount"] || 0,
        output_tokens: usage["candidatesTokenCount"] || 0
      }

      return result if candidates.blank?

      parts = candidates.first.dig("content", "parts") || []

      parts.each do |part|
        if part["text"].present?
          result[:content] = [result[:content], part["text"]].compact.join("")
        elsif part["functionCall"].present?
          fc = part["functionCall"]
          result[:tool_calls] << { name: fc["name"], input: fc["args"] || {} }
        end
      end

      result
    end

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
