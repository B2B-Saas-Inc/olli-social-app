# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::BaseService do
  # Returns nil for every admin setting except the ones given.
  def stub_admin_config(values = {})
    allow(Rails.cache).to receive(:read).and_return(nil)
    values.each do |key, value|
      allow(Rails.cache).to receive(:read).with("ai_config:#{key}").and_return(value)
    end
  end

  describe "fallback provider" do
    it "uses the provider the admin chose" do
      stub_admin_config(primary_provider: "gemini", fallback_provider: "openai")

      expect(described_class.new.send(:fallback_provider)).to eq(:openai)
    end

    it "ignores a fallback that is the provider that just failed" do
      stub_admin_config(primary_provider: "openai", fallback_provider: "openai")

      expect(described_class.new.send(:fallback_provider)).to eq(:gemini)
    end

    it "ignores a fallback the app has no service for" do
      stub_admin_config(fallback_provider: "cohere")

      expect(described_class.new(provider: :gemini).send(:fallback_provider)).to eq(:anthropic)
    end

    it "falls back between Gemini and Anthropic when nothing is chosen" do
      stub_admin_config

      expect(described_class.new(provider: :gemini).send(:fallback_provider)).to eq(:anthropic)
      expect(described_class.new(provider: :anthropic).send(:fallback_provider)).to eq(:gemini)
    end
  end

  describe "model resolution" do
    it "uses the saved primary model for the primary provider" do
      stub_admin_config(primary_provider: "openai", primary_model: "gpt-6-luna")

      expect(described_class.new.config[:model]).to eq("gpt-6-luna")
    end

    it "uses the saved fallback model for the fallback provider" do
      stub_admin_config(primary_provider: "gemini", fallback_model: "gpt-6-luna")

      expect(described_class.new(provider: :openai).config[:model]).to eq("gpt-6-luna")
    end

    it "uses a saved model that is not in the catalog, since it was checked when saved" do
      stub_admin_config(primary_provider: "anthropic", primary_model: "claude-sonnet-9-1")

      expect(described_class.new.config[:model]).to eq("claude-sonnet-9-1")
    end

    it "ignores a saved model that belongs to another provider" do
      stub_admin_config(primary_provider: "openai", fallback_model: "gpt-6-luna")

      expect(described_class.new(provider: :gemini).config[:model])
        .to eq(described_class::PROVIDER_CONFIGS.dig(:gemini, :model))
    end
  end

  describe "#provider_service" do
    before do
      allow(ENV).to receive(:[]).and_call_original
      allow(ENV).to receive(:[]).with("OPENAI_API_KEY").and_return("test-openai-key")
    end

    it "builds the OpenAI service when OpenAI is the primary provider" do
      stub_admin_config(primary_provider: "openai")

      expect(described_class.new.provider_service).to be_a(Ai::OpenaiService)
    end
  end

  it "has a service, a default model and a fallback for every catalog provider" do
    stub_admin_config

    Ai::ModelCatalog::PROVIDERS.map(&:to_sym).each do |name|
      expect(described_class::PROVIDER_CONFIGS.dig(name, :model)).to eq(Ai::ModelCatalog.default_model(name))
      expect(described_class::DEFAULT_FALLBACKS).to have_key(name)
    end
  end
end
