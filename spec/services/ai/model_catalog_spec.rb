# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::ModelCatalog do
  describe ".allowed?" do
    it "accepts known (provider, model) pairs across all providers" do
      expect(described_class.allowed?(provider: :gemini,    model: "gemini-3.6-flash")).to be true
      expect(described_class.allowed?(provider: "gemini",   model: "gemini-4-carbon")).to be true
      expect(described_class.allowed?(provider: :anthropic, model: "claude-sonnet-4-6")).to be true
      expect(described_class.allowed?(provider: :anthropic, model: "claude-opus-5-5")).to be true
      expect(described_class.allowed?(provider: "openai",   model: "gpt-6.2-sol")).to be true
    end

    it "lists Claude Sonnet 5.6" do
      expect(described_class.allowed?(provider: :anthropic, model: "claude-sonnet-5-6")).to be true
    end

    it "rejects models that look valid but are not in the catalog" do
      # Real-world regression: the production cache held a model id that the
      # provider listed but that our requests could not call. Retired ids are
      # the commonest case, so the catalog must refuse them.
      expect(described_class.allowed?(provider: :anthropic, model: "claude-sonnet-4-20250514")).to be false
      expect(described_class.allowed?(provider: :anthropic, model: "claude-3-haiku-20240307")).to be false
      expect(described_class.allowed?(provider: :gemini,    model: "gemini-2.0-flash")).to be false
    end

    it "does not offer a model under the wrong provider" do
      expect(described_class.allowed?(provider: :gemini, model: "claude-sonnet-4-6")).to be false
    end

    it "rejects unknown providers" do
      expect(described_class.allowed?(provider: :cohere, model: "command-r")).to be false
    end

    it "rejects blank and nil models" do
      expect(described_class.allowed?(provider: :gemini, model: "")).to be false
      expect(described_class.allowed?(provider: :gemini, model: "   ")).to be false
      expect(described_class.allowed?(provider: :gemini, model: nil)).to be false
    end
  end

  describe ".default_model" do
    it "returns the first listed model for each provider" do
      expect(described_class.default_model(:gemini)).to eq("gemini-3.6-flash")
      expect(described_class.default_model(:anthropic)).to eq("claude-sonnet-4-6")
      expect(described_class.default_model("openai")).to eq("gpt-6.2-sol")
    end

    it "returns nil for unsupported providers" do
      expect(described_class.default_model(:cohere)).to be_nil
    end
  end

  describe ".well_formed? and .usable?" do
    it "accepts an id with the provider's prefix that is not in the catalog" do
      expect(described_class.well_formed?(provider: :anthropic, model: "claude-sonnet-9")).to be true
      expect(described_class.usable?(provider: :anthropic, model: "claude-sonnet-9")).to be true
      expect(described_class.allowed?(provider: :anthropic, model: "claude-sonnet-9")).to be false
    end

    it "keeps one provider's model away from another" do
      expect(described_class.usable?(provider: :gemini, model: "claude-sonnet-4-6")).to be false
      expect(described_class.usable?(provider: :openai, model: "gemini-3.6-flash")).to be false
    end

    it "rejects ids that could change a request URL" do
      ["claude-a/../b", "claude-a?x=1", "claude-a b", "claude-", nil, ""].each do |model|
        expect(described_class.well_formed?(provider: :anthropic, model: model)).to be false
      end
    end
  end

  describe ".provider_supported?" do
    it "accepts known providers as both string and symbol" do
      expect(described_class.provider_supported?(:gemini)).to be true
      expect(described_class.provider_supported?("anthropic")).to be true
      expect(described_class.provider_supported?(:openai)).to be true
    end

    it "rejects unknown providers" do
      expect(described_class.provider_supported?(:cohere)).to be false
      expect(described_class.provider_supported?(nil)).to be false
    end
  end

  describe ".as_json" do
    it "returns a string-keyed hash safe to render as JSON" do
      catalog = described_class.as_json
      expect(catalog.keys).to contain_exactly("gemini", "anthropic", "openai")
      catalog.each_value { |list| expect(list).to all(be_a(String)) }
    end
  end
end
