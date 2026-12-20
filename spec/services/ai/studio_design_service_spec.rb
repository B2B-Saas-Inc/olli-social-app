# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::StudioDesignService do
  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }
  let(:gemini) { instance_double(Ai::GeminiService) }
  let(:reply) do
    {
      canvas: { width: 50, height: 50, background: { type: "solid", color: "palette.background" } },
      palette: { primary: "#112233" },
      fonts: { heading: "Oswald", body: "Lato" },
      layers: [
        { id: "bar", type: "shape", shape: "rect", x: 76, y: 76, width: 120, height: 14, fill: "palette.primary" },
        { id: "photo", type: "image", x: 76, y: 500, width: 400, height: 400, field: "photo", placeholder: "Team" },
        { id: "logo", type: "image", x: 76, y: 940, width: 200, height: 80, brand: "logo" },
        { id: "headline", type: "text", x: 76, y: 130, width: 928, height: 330, text: "Hiring now", field: "headline",
          style: { font: "heading", size: 96 } }
      ],
      fields: [{ key: "headline", label: "Headline", kind: "text", max_chars: 60 }]
    }.to_json
  end
  let(:result) { { content: reply, input_tokens: 900, output_tokens: 700 } }

  before do
    allow(Rails.cache).to receive(:read).and_call_original
    allow(Rails.cache).to receive(:read).with("ai_config:studio_provider").and_return("gemini")
    allow(Ai::GeminiService).to receive(:new).and_return(gemini)
    allow(gemini).to receive(:generate_text).and_return(result)
  end

  it "designs at the size asked for, whatever size the reply names, and logs one AI request", :aggregate_failures do
    out = described_class.new.design(workspace: workspace, user: user, prompt: "A hiring announcement", size: "4:5")

    expect(out[:definition]["canvas"]).to include("width" => 1080, "height" => 1350)
    expect(out[:definition]["layers"].pluck("id")).to eq(%w[bar photo logo headline])
    expect(out[:definition]["fields"].pluck("key")).to contain_exactly("photo", "headline")
    expect(workspace.ai_usage_logs.sole).to have_attributes(feature: "studio_design", input_tokens: 900, output_tokens: 700)
    expect(gemini).to have_received(:generate_text).with(hash_including(prompt: a_string_including("A hiring announcement", "1080 × 1350")))
  end

  it "tells the model the workspace's brand colours when it has a kit" do
    BrandKit.new(workspace).update!(palette: { primary: "#AA0000" })

    described_class.new.design(workspace: workspace, user: user, prompt: "A hiring announcement")

    expect(gemini).to have_received(:generate_text).with(hash_including(prompt: a_string_including("primary #AA0000")))
  end

  it "makes a finished one-off for a post: its words in the brief, no empty photo slots", :aggregate_failures do
    out = described_class.new.design(workspace: workspace, user: user, prompt: "Hiring", post: "We are hiring two engineers.")

    expect(out[:definition]["layers"].pluck("id")).to eq(%w[bar logo headline])
    expect(gemini).to have_received(:generate_text).with(hash_including(prompt: a_string_including("We are hiring two engineers.")))
  end

  it "counts the request even when the reply is unusable" do
    allow(gemini).to receive(:generate_text).and_return(result.merge(content: "Sorry."))

    expect { described_class.new.design(workspace: workspace, user: user, prompt: "x") }
      .to raise_error(Studio::TemplateSchema::Invalid)
    expect(workspace.ai_usage_logs.count).to eq(1)
  end

  it "stops before calling a provider when the month's requests are used" do
    log_ai_requests(workspace, 100)

    expect { described_class.new.design(workspace: workspace, user: user, prompt: "x") }
      .to raise_error(Ai::BaseService::QuotaExceededError)
    expect(gemini).not_to have_received(:generate_text)
  end
end
