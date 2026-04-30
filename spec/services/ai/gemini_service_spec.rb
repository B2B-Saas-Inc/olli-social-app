# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::GeminiService do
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
    allow(ENV).to receive(:[]).with("GOOGLE_GEMINI_API_KEY").and_return("test-gemini-key")
    allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
    allow(ENV).to receive(:[]).with("AI_PROVIDER").and_return("gemini")

    # Stub circuit breakers config
    breakers = { gemini: fake_circuit_breaker, anthropic: instance_double(CircuitBreaker) }
    allow(Rails.application.config).to receive(:circuit_breakers).and_return(breakers)

    # Stub cache reads so resolved_provider / resolved_model don't fail
    allow(Rails.cache).to receive(:read).and_return(nil)
  end

  # ------------------------------------------------------------------ #
  # Circuit-breaker wiring                                              #
  # ------------------------------------------------------------------ #
  describe "circuit breaker wiring" do
    it "returns the :gemini circuit breaker from Rails.application.config.circuit_breakers" do
      service = described_class.new
      cb = service.send(:circuit_breaker)
      expect(cb).to eq(fake_circuit_breaker)
    end

    it "delegates API calls through the circuit breaker" do
      service = described_class.new

      stub_request(:post, %r{generativelanguage\.googleapis\.com})
        .to_return(
          status: 200,
          body: {
            candidates: [{ content: { parts: [{ text: "Hello" }] } }],
            usageMetadata: { promptTokenCount: 10, candidatesTokenCount: 5 }
          }.to_json,
          headers: { "Content-Type" => "application/json" }
        )

      service.generate_text(prompt: "Hi")

      expect(fake_circuit_breaker).to have_received(:call).once
    end
  end

  # ------------------------------------------------------------------ #
  # Env var fallback behaviour                                          #
  # ------------------------------------------------------------------ #
  describe "API key resolution" do
    context "when GOOGLE_GEMINI_API_KEY is set" do
      before do
        allow(ENV).to receive(:[]).with("GOOGLE_GEMINI_API_KEY").and_return("canonical-key")
        allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("legacy-key")
      end

      it "uses GOOGLE_GEMINI_API_KEY as the canonical key" do
        service = described_class.new
        api_key = service.instance_variable_get(:@api_key)
        expect(api_key).to eq("canonical-key")
      end
    end

    context "when only GEMINI_API_KEY is set (deprecated fallback)" do
      before do
        allow(ENV).to receive(:[]).with("GOOGLE_GEMINI_API_KEY").and_return(nil)
        allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("legacy-key")
      end

      it "falls back to GEMINI_API_KEY" do
        service = described_class.new
        api_key = service.instance_variable_get(:@api_key)
        expect(api_key).to eq("legacy-key")
      end

      it "logs a deprecation warning" do
        allow(Rails.logger).to receive(:warn)
        described_class.new
        expect(Rails.logger).to have_received(:warn).with(/GEMINI_API_KEY is deprecated/)
      end
    end

    context "when neither env var is set" do
      before do
        allow(ENV).to receive(:[]).with("GOOGLE_GEMINI_API_KEY").and_return(nil)
        allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return(nil)
      end

      it "raises ProviderError with a helpful message" do
        expect { described_class.new }.to raise_error(
          Ai::BaseService::ProviderError,
          /Gemini API key not configured.*GOOGLE_GEMINI_API_KEY/
        )
      end
    end

    context "when the env var is set to an empty string" do
      before do
        allow(ENV).to receive(:[]).with("GOOGLE_GEMINI_API_KEY").and_return("")
        allow(ENV).to receive(:[]).with("GEMINI_API_KEY").and_return("")
      end

      it "raises ProviderError (blank keys are rejected)" do
        expect { described_class.new }.to raise_error(
          Ai::BaseService::ProviderError,
          /Gemini API key not configured/
        )
      end
    end
  end
end
