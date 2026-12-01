# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::AnthropicService do
  # ------------------------------------------------------------------ #
  # Helpers                                                             #
  # ------------------------------------------------------------------ #
  let(:fake_circuit_breaker) do
    instance_double(CircuitBreaker).tap do |cb|
      allow(cb).to receive(:call).and_yield
    end
  end

  before do
    # Provide a valid API key by default
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("test-anthropic-key")
    allow(ENV).to receive(:[]).with("AI_PROVIDER").and_return("gemini")

    # Stub circuit breakers config
    breakers = { gemini: instance_double(CircuitBreaker), anthropic: fake_circuit_breaker }
    allow(Rails.application.config).to receive(:circuit_breakers).and_return(breakers)

    # Stub cache reads so resolved_provider / resolved_model don't fail
    allow(Rails.cache).to receive(:read).and_return(nil)
  end

  # ------------------------------------------------------------------ #
  # Circuit-breaker wiring                                              #
  # ------------------------------------------------------------------ #
  describe "circuit breaker wiring" do
    it "returns the :anthropic circuit breaker from Rails.application.config.circuit_breakers" do
      service = described_class.new
      cb = service.send(:circuit_breaker)
      expect(cb).to eq(fake_circuit_breaker)
    end

    it "delegates API calls through the circuit breaker" do
      service = described_class.new

      stub_request(:post, %r{api\.anthropic\.com/v1/messages})
        .to_return(
          status: 200,
          body: {
            content: [{ type: "text", text: "Hello" }],
            usage: { input_tokens: 10, output_tokens: 5 }
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      service.generate_text(prompt: "Hi")

      expect(fake_circuit_breaker).to have_received(:call).once
    end
  end

  # ------------------------------------------------------------------ #
  # API key resolution                                                  #
  # ------------------------------------------------------------------ #
  describe "API key resolution" do
    context "when ANTHROPIC_API_KEY is set" do
      before do
        allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("my-anthropic-key")
      end

      it "uses ANTHROPIC_API_KEY" do
        service = described_class.new
        api_key = service.instance_variable_get(:@api_key)
        expect(api_key).to eq("my-anthropic-key")
      end
    end

    context "when ANTHROPIC_API_KEY is not set" do
      before do
        allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return(nil)
      end

      it "raises ProviderError with a helpful message" do
        expect { described_class.new }.to raise_error(
          Ai::BaseService::ProviderError,
          /Anthropic API key not configured.*ANTHROPIC_API_KEY/
        )
      end
    end

    context "when ANTHROPIC_API_KEY is blank" do
      before do
        allow(ENV).to receive(:[]).with("ANTHROPIC_API_KEY").and_return("")
      end

      it "raises ProviderError (blank keys are rejected)" do
        expect { described_class.new }.to raise_error(
          Ai::BaseService::ProviderError,
          /Anthropic API key not configured/
        )
      end
    end
  end

  # ------------------------------------------------------------------ #
  # Request shape per model                                             #
  # ------------------------------------------------------------------ #
  describe "request shape" do
    let(:messages_endpoint) { %r{api\.anthropic\.com/v1/messages} }

    # The service reads its model from whichever config key matches its role,
    # so both are stubbed to keep these examples independent of AI_PROVIDER.
    def use_model(model)
      allow(Rails.cache).to receive(:read).with("ai_config:primary_model").and_return(model)
      allow(Rails.cache).to receive(:read).with("ai_config:fallback_model").and_return(model)
    end

    def sent_body
      body = nil
      expect(a_request(:post, messages_endpoint).with { |req| body = JSON.parse(req.body) }).to have_been_made
      body
    end

    before do
      stub_request(:post, messages_endpoint)
        .to_return(
          status: 200,
          body: {
            content: [{ type: "text", text: "Hello" }],
            usage: { input_tokens: 10, output_tokens: 5 }
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )
    end

    it "sends temperature to a model that accepts sampling parameters" do
      use_model("claude-sonnet-4-6")

      described_class.new.generate_text(prompt: "Hi", max_tokens: 1024, temperature: 0.3)

      expect(sent_body).to include("model" => "claude-sonnet-4-6", "max_tokens" => 1024, "temperature" => 0.3)
    end

    it "omits temperature and leaves room for thinking on later models" do
      use_model("claude-sonnet-5-5")

      described_class.new.generate_text(prompt: "Hi", max_tokens: 1024, temperature: 0.3)

      expect(sent_body).to include(
        "model" => "claude-sonnet-5-5",
        "max_tokens" => 1024 + described_class::THINKING_HEADROOM_TOKENS
      )
      expect(sent_body).not_to have_key("temperature")
    end

    it "applies the same shape to tool calls" do
      use_model("claude-opus-5-5")
      tools = [{ name: "lookup", description: "Look something up", parameters: { type: "object", properties: {} } }]

      described_class.new.generate_with_tools(messages: [{ role: "user", content: "Hi" }], tools: tools)

      expect(sent_body).not_to have_key("temperature")
    end

    it "only names sampling models that are on the allowlist" do
      expect(Ai::ModelCatalog::MODELS[:anthropic]).to include(*described_class::SAMPLING_MODELS)
    end

    # The avatar sends the default model through ruby-pi, which this service's
    # request shaping does not cover, so the default has to be a model that
    # needs none.
    it "keeps the default Anthropic model on one that needs no request changes" do
      expect(described_class::SAMPLING_MODELS).to include(Ai::ModelCatalog.default_model(:anthropic))
    end
  end
end
