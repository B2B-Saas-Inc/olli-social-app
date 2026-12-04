# frozen_string_literal: true

module Ai
  # Traces every completion a RubyPi provider makes. Extended onto the provider
  # instances inside RubyPi::LLM::Fallback, so a fallback records both the
  # failed call and the one that answered, each under its own model.
  module ObservedRubyPiProvider
    def self.wrap(provider, trace:, span_name:)
      provider.extend(self)
      provider.olli_trace = trace
      provider.olli_span_name = span_name
      provider
    end

    attr_accessor :olli_trace, :olli_span_name

    def complete(messages:, tools: [], stream: false, &block)
      started = monotonic
      first_token = nil
      observer = block && lambda do |event|
        first_token ||= monotonic - started if event.text_delta?
        block.call(event)
      end

      response = super(messages: messages, tools: tools, stream: stream, &observer)
      record(messages, tools, stream, monotonic - started, response: response, first_token: first_token)
      response
    rescue StandardError => e
      record(messages, tools, stream, monotonic - started, error: e)
      raise
    end

    private

    def record(messages, tools, stream, latency, response: nil, first_token: nil, error: nil)
      usage = response&.usage || {}
      Ai::Observability.generation(
        trace: olli_trace,
        span_name: olli_span_name,
        provider: provider_name,
        model: model_name,
        input: messages,
        output: response && [{ role: "assistant", content: response.content,
                               tool_calls: response.tool_calls.map(&:to_h).presence }.compact],
        input_tokens: usage[:prompt_tokens] || usage[:input_tokens],
        output_tokens: usage[:completion_tokens] || usage[:output_tokens],
        stop_reason: response&.finish_reason,
        tools: tools.map { |tool| tool.respond_to?(:name) ? { type: "function", function: { name: tool.name } } : tool },
        stream: stream,
        time_to_first_token: first_token,
        latency: latency,
        error: error,
        http_status: error.respond_to?(:status_code) ? error.status_code : nil
      )
    rescue StandardError => e
      Rails.logger.warn("[AI] Failed to trace agent completion: #{e.message}")
    end

    def monotonic
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end
  end
end
