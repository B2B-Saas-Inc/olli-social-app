# frozen_string_literal: true

module Ai
  class GeminiService < BaseService
    API_BASE = "https://generativelanguage.googleapis.com/v1beta"
    MAX_RETRIES = 3

    def initialize
      super(provider: :gemini)
      @api_key = resolve_api_key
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

      input_messages = []
      input_messages << { role: "system", content: system_prompt } if system_prompt.present?
      input_messages << { role: "user", content: prompt }

      response = observed_request(body, input: input_messages)
      text = extract_text(response)
      usage = response.dig("usageMetadata") || {}

      {
        content: text,
        input_tokens: usage["promptTokenCount"],
        output_tokens: usage["candidatesTokenCount"],
        input_messages: input_messages,
        output_content: text
      }
    end

    # One user turn with an image ahead of the text, answered as JSON. The image
    # goes inline as base64; observability gets a placeholder instead of the bytes.
    def generate_text_with_image(prompt:, image:, media_type:, system_prompt: nil, max_tokens: 8192, temperature: 0.2)
      body = {
        contents: [{
          role: "user",
          parts: [
            { inline_data: { mime_type: media_type, data: Base64.strict_encode64(image) } },
            { text: prompt }
          ]
        }],
        generationConfig: { maxOutputTokens: max_tokens, temperature: temperature, responseMimeType: "application/json" }
      }
      body[:systemInstruction] = { parts: [{ text: system_prompt }] } if system_prompt.present?

      input_messages = []
      input_messages << { role: "system", content: system_prompt } if system_prompt.present?
      input_messages << { role: "user", content: "#{Ai::ImageInput.describe(image, media_type)}\n\n#{prompt}" }

      response = observed_request(body, input: input_messages)
      text = extract_text(response)
      usage = response.dig("usageMetadata") || {}

      {
        content: text,
        input_tokens: usage["promptTokenCount"],
        output_tokens: usage["candidatesTokenCount"],
        input_messages: input_messages,
        output_content: text
      }
    end

    # Generate a response with function calling support.
    # Returns { content:, tool_calls:, input_tokens:, output_tokens:, input_messages:, output_content: }
    def generate_with_tools(messages:, tools:, system_prompt: nil)
      contents = build_chat_contents(messages, system_prompt: system_prompt)
      gemini_tools = build_gemini_tools(tools)

      body = {
        contents: contents,
        generationConfig: { maxOutputTokens: 4096, temperature: 0.7 }
      }
      body[:tools] = gemini_tools if gemini_tools.any?

      # Gemini uses systemInstruction for system prompts
      body[:systemInstruction] = { parts: [{ text: system_prompt }] } if system_prompt.present?

      response = observed_request(body, input: messages)
      result = parse_tool_response(response)
      result[:input_messages] = messages
      result[:output_content] = result[:content]
      result
    end

    def generate_json(prompt:, schema:, system_prompt: nil)
      json_prompt = <<~PROMPT
        #{prompt}

        You MUST respond with valid JSON matching this schema:
        #{schema.to_json}

        CRITICAL: Your entire response must be ONLY valid JSON. No text before or after. No markdown fences.
      PROMPT

      result = generate_text(prompt: json_prompt, system_prompt: system_prompt, temperature: 0.3, max_tokens: 4096)
      text = result[:content]
      parse_json_response(text)
    rescue JSON::ParserError => e
      Rails.logger.warn("[GeminiService] JSON parse failed, retrying with correction: #{e.message}")
      retry_prompt = "Your previous response was not valid JSON. Convert this content into the requested JSON format:\n\n#{text}\n\nSchema: #{schema.to_json}\n\nRespond with ONLY valid JSON."
      retry_result = generate_text(prompt: retry_prompt, temperature: 0.1, max_tokens: 4096)
      retry_text = retry_result[:content]
      begin
        parse_json_response(retry_text)
      rescue JSON::ParserError => e2
        Rails.logger.error("[GeminiService] JSON retry also failed: #{e2.message}")
        raise ProviderError, "Failed to parse AI response as JSON"
      end
    end

    private

    def observed_request(body, input:)
      observe_generation(input: input, max_tokens: body.dig(:generationConfig, :maxOutputTokens),
                         temperature: body.dig(:generationConfig, :temperature),
                         tools: body[:tools]) { request_with_backoff(body: body) }
    end

    # Thinking tokens are billed as output but reported apart from the reply.
    def describe(response)
      usage = response["usageMetadata"] || {}
      candidate = Array(response["candidates"]).first || {}
      output = [usage["candidatesTokenCount"], usage["thoughtsTokenCount"]].compact
      {
        model: response["modelVersion"],
        output: [{ role: "assistant", content: candidate.dig("content", "parts") }],
        input_tokens: usage["promptTokenCount"],
        output_tokens: (output.sum if output.any?),
        cache_read_tokens: usage["cachedContentTokenCount"],
        stop_reason: candidate["finishReason"]
      }
    end

    # Resolve the Gemini API key from environment variables.
    #
    # Canonical env var: GOOGLE_GEMINI_API_KEY
    # Deprecated fallback: GEMINI_API_KEY
    #
    # Raises ProviderError if neither is set or the resolved value is blank.
    def resolve_api_key
      key = ENV["GOOGLE_GEMINI_API_KEY"].presence || ENV["GEMINI_API_KEY"].presence
      if key.nil?
        raise ProviderError,
              "Gemini API key not configured. Set GOOGLE_GEMINI_API_KEY (preferred) or GEMINI_API_KEY."
      end
      if ENV["GEMINI_API_KEY"].present? && ENV["GOOGLE_GEMINI_API_KEY"].blank?
        Rails.logger.warn(
          "[GeminiService] GEMINI_API_KEY is deprecated. Please migrate to GOOGLE_GEMINI_API_KEY."
        )
      end
      key
    end

    def parse_json_response(text)
      # Strip markdown fences
      cleaned = text.gsub(/```(?:json)?\s*/m, "").gsub(/```\s*/m, "").strip
      # Try direct parse first
      return JSON.parse(cleaned) if cleaned.start_with?("{", "[")

      # Extract JSON object or array from anywhere in the response
      json_match = cleaned.match(/(\{[\s\S]*\}|\[[\s\S]*\])/)
      raise JSON::ParserError, "No JSON found in response" unless json_match

      JSON.parse(json_match[1])
    end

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
        decl[:parameters] = t[:parameters] if t[:parameters].present?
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

    # Execute an API request with retries, timeout, and circuit breaker.
    #
    # The circuit breaker tracks consecutive failures and opens after 3,
    # rejecting subsequent calls for 30 seconds (MEDIUM-10).
    def request_with_backoff(body:)
      retries = 0

      begin
        circuit_breaker.call do
          response = connection.post(
            "/v1beta/models/#{config[:model]}:generateContent",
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
        end # circuit_breaker.call
      rescue CircuitBreaker::CircuitOpenError => e
        raise ProviderError, e.message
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
        # A header, not ?key=: URLs end up in proxy and error logs.
        f.headers["x-goog-api-key"] = @api_key
        f.options.timeout = 60
        f.options.open_timeout = 10
        f.adapter Faraday.default_adapter
      end
    end

    # Look up the Gemini circuit breaker instance from the app-wide registry.
    def circuit_breaker
      Rails.application.config.circuit_breakers[:gemini]
    end
  end
end
