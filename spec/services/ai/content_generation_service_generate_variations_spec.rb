# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::ContentGenerationService, "#generate_variations" do
  let(:workspace) { create(:workspace, settings: { "brand_block_list" => ["synergy"], "ai_instructions" => "No emojis." }) }
  let(:user) { workspace.owner }
  let(:service) { described_class.new(provider: :gemini) }
  let(:provider) { instance_double(Ai::GeminiService) }

  before do
    allow(service).to receive(:provider_service).and_return(provider)
    allow(provider).to receive(:generate_json).and_return([{ "content" => "One" }, { "content" => "Two" }])
  end

  it "sends the workspace's instructions and blocked words with the variations request" do
    result = service.generate_variations(content: "Our launch", platform: "linkedin", workspace: workspace,
                                         user: user, count: 2)

    expect(result).to eq([{ content: "One" }, { content: "Two" }])
    expect(provider).to have_received(:generate_json) do |system_prompt:, **|
      expect(system_prompt).to include("synergy", "No emojis.")
    end
  end

  it "writes in a natural tone unless asked otherwise, and understands the assistant's tone names" do
    expect(described_class.tone_description(nil)).to eq(described_class::TONE_DESCRIPTIONS["natural"])
    expect(described_class.tone_description("friendly")).to eq(described_class::TONE_DESCRIPTIONS["casual"])
    expect(described_class.tone_description("humorous")).to eq(described_class::TONE_DESCRIPTIONS["witty"])
    expect(described_class.tone_description("professional")).to include("formal")
  end
end
