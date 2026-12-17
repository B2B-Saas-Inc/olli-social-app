# frozen_string_literal: true

# A RubyPi provider that answers with the responses it is given, in order, so
# agent specs can run the real agent loop without calling a model.
class FakeAgentProvider
  attr_reader :calls

  def initialize(*responses, provider: :anthropic, model: "claude-test")
    @responses = responses
    @provider = provider
    @model = model
    @calls = []
  end

  def provider_name
    @provider
  end

  def model_name
    @model
  end

  def complete(messages:, tools: [], stream: false) # rubocop:disable Lint/UnusedMethodArgument
    @calls << messages
    response = @responses.shift || raise("FakeAgentProvider has no response left")
    raise response if response.is_a?(Exception)

    response
  end

  def self.text(content, input_tokens: 100, output_tokens: 20)
    RubyPi::LLM::Response.new(content: content, usage: { input_tokens: input_tokens, output_tokens: output_tokens },
                              finish_reason: "stop")
  end

  def self.tool_call(name, arguments = {}, input_tokens: 100, output_tokens: 20)
    RubyPi::LLM::Response.new(
      content: nil,
      tool_calls: [RubyPi::LLM::ToolCall.new(id: "call-#{SecureRandom.hex(3)}", name: name.to_s, arguments: arguments)],
      usage: { input_tokens: input_tokens, output_tokens: output_tokens }, finish_reason: "tool_calls"
    )
  end
end
