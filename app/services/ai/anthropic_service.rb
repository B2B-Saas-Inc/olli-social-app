# frozen_string_literal: true

module Ai
  class AnthropicService < BaseService
    API_BASE = "https://api.anthropic.com"
    API_VERSION = "2023-06-01"
    MAX_RETRIES = 3

    # The only allowlisted models that still take sampling parameters and do
    # not think unless asked. Every later Claude model returns a 400 for a
    # non-default temperature.
    SAMPLING_MODELS = %w[
      claude-sonnet-4-6
      claude-opus-4-6
      claude-haiku-4-5-20251001
    ].freeze

    # Later models think by default (or count more tokens for the same text),
    # and max_tokens caps thinking and the visible reply together. Without
    # room for the thinking, a short reply can come back cut off or empty.
    THINKING_HEADROOM_TOKENS = 4096

    def initialize
      super(provider: :anthropic)
      @api_key = resolve_api_key
    end

    def generate_text(prompt:, system_prompt: nil, max_tokens: 1024, temperature: 0.7)
      messages = [{ role: "user", content: prompt }]

      body = {
        model: config[:model],
        messages: messages
      }.merge(generation_params(max_tokens: max_tokens, temperature: temperature))
      body[:system] = system_prompt if system_prompt.present?

      input_messages = messages.dup
      input_messages.unshift({ role: "system", content: system_prompt }) if system_prompt.present?

      response = observed_request(body, input: input_messages)
      text = extract_text(response)

      {
        content: text,
        input_tokens: response.dig("usage", "input_tokens"),
        output_tokens: response.dig("usage", "output_tokens"),
        input_messages: input_messages,
        output_content: text
      }
    end

    # One user turn with an image ahead of the text. The image goes inline as
    # base64; observability gets a placeholder instead of the bytes.
    def generate_text_with_image(prompt:, image:, media_type:, system_prompt: nil, max_tokens: 4096, temperature: 0.2)
      content = [
        { type: "image", source: { type: "base64", media_type: media_type, data: Base64.strict_encode64(image) } },
        { type: "text", text: prompt }
      ]
      body = {
        model: config[:model],
        messages: [{ role: "user", content: content }]
      }.merge(generation_params(max_tokens: max_tokens, temperature: temperature))
      body[:system] = system_prompt if system_prompt.present?

      input_messages = []
      input_messages << { role: "system", content: system_prompt } if system_prompt.present?
      input_messages << { role: "user", content: "#{Ai::ImageInput.describe(image, media_type)}\n\n#{prompt}" }

      response = observed_request(body, input: input_messages)
      text = extract_text(response)

      {
        content: text,
        input_tokens: response.dig("usage", "input_tokens"),
        output_tokens: response.dig("usage", "output_tokens"),
        input_messages: input_messages,
        output_content: text
      }
    end

    # Generate a response with function calling support.
    # Returns { content:, tool_calls:, input_tokens:, output_tokens:, input_messages:, output_content: }
    # Matches the same signature and return shape as GeminiService#generate_with_tools
    # so AvatarService#call_with_tools can use either provider interchangeably.
    def generate_with_tools(messages:, tools:, system_prompt: nil)
      anthropic_tools = build_anthropic_tools(tools)
      anthropic_messages = build_chat_messages(messages)

      body = {
        model: config[:model],
        messages: anthropic_messages,
        tools: anthropic_tools
      }.merge(generation_params(max_tokens: 4096, temperature: 0.7))
      body[:system] = system_prompt if system_prompt.present?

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

    def observed_request(body, input:)
      observe_generation(input: input, max_tokens: body[:max_tokens], temperature: body[:temperature],
                         tools: body[:tools]) { request_with_backoff(body: body) }
    end

    # Anthropic reports cached input separately from input_tokens.
    def describe(response)
      usage = response["usage"] || {}
      {
        model: response["model"],
        output: [{ role: "assistant", content: response["content"] }],
        input_tokens: usage["input_tokens"],
        output_tokens: usage["output_tokens"],
        cache_read_tokens: usage["cache_read_input_tokens"],
        cache_creation_tokens: usage["cache_creation_input_tokens"],
        stop_reason: response["stop_reason"]
      }
    end

    # Output-limit and sampling parameters in the shape the configured model
    # accepts. See SAMPLING_MODELS and THINKING_HEADROOM_TOKENS.
    def generation_params(max_tokens:, temperature:)
      return { max_tokens: max_tokens, temperature: temperature } if SAMPLING_MODELS.include?(config[:model])

      { max_tokens: max_tokens + THINKING_HEADROOM_TOKENS }
    end

    # Resolve the Anthropic API key from environment variables.
    #
    # Raises ProviderError if ANTHROPIC_API_KEY is not set or is blank.
    def resolve_api_key
      key = ENV["ANTHROPIC_API_KEY"].presence
      if key.nil?
        raise ProviderError,
              "Anthropic API key not configured. Set ANTHROPIC_API_KEY."
      end
      key
    end

    def parse_json_response(text)
      cleaned = text.gsub(/```(?:json)?\s*/m, "").gsub(/```\s*/m, "").strip
      return JSON.parse(cleaned) if cleaned.start_with?("{", "[")

      json_match = cleaned.match(/(\{[\s\S]*\}|\[[\s\S]*\])/)
      raise JSON::ParserError, "No JSON found in response" unless json_match

      JSON.parse(json_match[1])
    end

    # Convert Olli tool definitions to Anthropic format.
    # Olli format: { name:, description:, parameters: { type: "object", properties: {...} } }
    # Anthropic format: { name:, description:, input_schema: { type: "object", properties: {...} } }
    def build_anthropic_tools(tool_defs)
      tool_defs.map do |t|
        tool = { name: t[:name], description: t[:description] }
        tool[:input_schema] = t[:parameters] if t[:parameters].present?
        tool
      end
    end

    # Convert conversation messages to Anthropic's message format.
    # Handles user, assistant (with optional tool_calls), and tool result messages.
    def build_chat_messages(messages)
      result = []

      messages.each do |msg|
        case msg[:role]
        when "system"
          # Anthropic uses top-level `system` param, skip in messages
          next
        when "user"
          result << { role: "user", content: msg[:content] }
        when "assistant"
          content_blocks = []
          content_blocks << { type: "text", text: msg[:content] } if msg[:content].present?

          if msg[:tool_calls].present?
            msg[:tool_calls].each do |tc|
              content_blocks << {
                type: "tool_use",
                id: tc[:id] || "tool_#{SecureRandom.hex(8)}",
                name: tc[:name],
                input: tc[:input] || {}
              }
            end
          end

          result << { role: "assistant", content: content_blocks } if content_blocks.any?
        when "tool"
          result << {
            role: "user",
            content: [{
              type: "tool_result",
              tool_use_id: msg[:tool_call_id] || "tool_#{SecureRandom.hex(8)}",
              content: msg[:content].is_a?(String) ? msg[:content] : msg[:content].to_json
            }]
          }
        end
      end

      result
    end

    # Parse Anthropic response into the same shape as GeminiService#parse_tool_response.
    # Returns: { content:, tool_calls: [{id:, name:, input:}], input_tokens:, output_tokens: }
    def parse_tool_response(response)
      content_blocks = response["content"] || []
      usage = response["usage"] || {}

      result = {
        content: nil,
        tool_calls: [],
        input_tokens: usage["input_tokens"] || 0,
        output_tokens: usage["output_tokens"] || 0
      }

      content_blocks.each do |block|
        case block["type"]
        when "text"
          result[:content] = [result[:content], block["text"]].compact.join("")
        when "tool_use"
          result[:tool_calls] << {
            id: block["id"],
            name: block["name"],
            input: block["input"] || {}
          }
        end
      end

      result
    end

    # Execute an API request with retries, timeout, and circuit breaker.
    #
    # The circuit breaker tracks consecutive failures and opens after 3,
    # rejecting subsequent calls for 30 seconds (MEDIUM-10).
    def request_with_backoff(body:)
      retries = 0

      begin
        circuit_breaker.call do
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
        end # circuit_breaker.call
      rescue CircuitBreaker::CircuitOpenError => e
        raise ProviderError, e.message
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

    # Look up the Anthropic circuit breaker instance from the app-wide registry.
    def circuit_breaker
      Rails.application.config.circuit_breakers[:anthropic]
    end
  end
end
