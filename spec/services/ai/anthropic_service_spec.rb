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
end
