# frozen_string_literal: true

require "rails_helper"

RSpec.describe Ai::StudioTemplateService do
  let(:workspace) { create(:workspace) }
  let(:user) { workspace.owner }
  let(:template) do
    workspace.studio_templates.create!(name: "Launch", created_by: user).tap do |t|
      t.source_image.attach(io: Rails.root.join("spec/fixtures/files/studio_post.png").open, filename: "post.png",
                            content_type: "image/png")
    end
  end
  let(:prepared) { Ai::ImageInput::Prepared.new(data: "png-bytes", media_type: "image/png", width: 1000, height: 2000) }
  let(:gemini) { instance_double(Ai::GeminiService) }
  let(:anthropic) { instance_double(Ai::AnthropicService) }
  let(:reply) do
    {
      creative_box: [0, 250, 1000, 875], # 1000 x 1250 px of a 1000 x 2000 screenshot: 4:5
      caption: { text: "Big news today" },
      palette: { primary: "#112233" },
      fonts: { heading: "Oswald", body: "Lato" },
      layers: [
        { id: "photo", type: "image", x: 0, y: 0, width: 1000, height: 500, field: "photo" },
        { id: "headline", type: "text", x: 100, y: 600, width: 800, height: 200, text: "We raised", field: "headline",
          style: { font: "heading", size: 60, min_size: 30 } }
      ]
    }.to_json
  end
  let(:result) { { content: reply, input_tokens: 1200, output_tokens: 300 } }

  before do
    allow(Rails.cache).to receive(:read).and_call_original
    allow(Rails.cache).to receive(:read).with("ai_config:studio_provider").and_return("gemini")
    allow(Ai::ImageInput).to receive(:prepare).and_return(prepared)
    allow(Ai::GeminiService).to receive(:new).and_return(gemini)
    allow(Ai::AnthropicService).to receive(:new).and_return(anthropic)
  end

  describe "#extract" do
    it "scales the reply onto the nearest social size" do
      allow(gemini).to receive(:generate_text_with_image).and_return(result)

      out = described_class.new.extract(template: template, user: user)

      definition = out[:definition]
      expect(definition["canvas"]).to include("width" => 1080, "height" => 1350)
      headline = definition["layers"].find { |l| l["id"] == "headline" }
      expect(headline).to include("x" => 108, "y" => 810, "width" => 864, "height" => 270)
      expect(headline["style"]).to include("size" => 81, "min_size" => 40.5)
      expect(out[:source_box]).to eq([0.0, 0.25, 1.0, 0.875])
    end

    it "keeps the caption and fonts, sends the image and logs one AI request" do
      allow(gemini).to receive(:generate_text_with_image).and_return(result)

      definition = described_class.new.extract(template: template, user: user)[:definition]

      expect(definition["caption"]).to eq("text" => "Big news today", "field" => "caption")
      expect(definition["fonts"]).to eq("heading" => "Oswald", "body" => "Lato")
      expect(workspace.ai_usage_logs.sole).to have_attributes(feature: "studio_extract", input_tokens: 1200, output_tokens: 300)
      expect(gemini).to have_received(:generate_text_with_image)
        .with(hash_including(image: "png-bytes", media_type: "image/png"))
    end

    it "keeps a shape far from any standard size instead of squashing it" do
      tall = JSON.parse(reply).merge("creative_box" => [0, 0, 300, 1000]).to_json # 300 x 2000 px
      allow(gemini).to receive(:generate_text_with_image).and_return(result.merge(content: tall))

      canvas = described_class.new.extract(template: template, user: user)[:definition]["canvas"]
      expect(canvas).to include("width" => 600, "height" => 4000)
    end

    it "asks Claude when Gemini fails" do
      allow(gemini).to receive(:generate_text_with_image).and_raise(Ai::BaseService::ProviderError, "down")
      allow(anthropic).to receive(:generate_text_with_image).and_return(result)

      expect(described_class.new.extract(template: template, user: user)[:definition]["layers"].size).to eq(2)
    end

    it "never asks OpenAI, which is not wired for images" do
      allow(Rails.cache).to receive(:read).with("ai_config:studio_provider").and_return("openai")
      allow(gemini).to receive(:generate_text_with_image).and_return(result)

      described_class.new.extract(template: template, user: user)
      expect(gemini).to have_received(:generate_text_with_image)
    end

    it "counts the request even when the reply is unusable" do
      allow(gemini).to receive(:generate_text_with_image).and_return(result.merge(content: "Sorry, I can't."))

      expect { described_class.new.extract(template: template, user: user) }
        .to raise_error(Studio::TemplateSchema::Invalid)
      expect(workspace.ai_usage_logs.count).to eq(1)
    end

    it "stops before calling a provider when the month's requests are used" do
      log_ai_requests(workspace, 100)
      allow(gemini).to receive(:generate_text_with_image)

      expect { described_class.new.extract(template: template, user: user) }
        .to raise_error(Ai::BaseService::QuotaExceededError)
      expect(gemini).not_to have_received(:generate_text_with_image)
    end
  end

  describe "#suggest_copy" do
    let(:ready) do
      template.update!(status: "ready", definition: Studio::TemplateSchema.normalize(JSON.parse(reply)))
      template
    end

    before { allow(Rails.cache).to receive(:read).with("ai_config:primary_provider").and_return("gemini") }

    it "returns text for the text fields only, within their limits" do
      allow(gemini).to receive(:generate_text).and_return(
        content: { headline: "x" * 200, caption: "New caption", photo: "ignored" }.to_json, input_tokens: 10, output_tokens: 5
      )

      copy = described_class.new.suggest_copy(template: ready, topic: "Our new office", user: user)

      limit = ready.fields.find { |f| f["key"] == "headline" }["max_chars"]
      expect(copy).to eq("headline" => "x" * limit, "caption" => "New caption")
      expect(workspace.ai_usage_logs.sole.feature).to eq("studio_copy")
      expect(gemini).to have_received(:generate_text).with(hash_including(prompt: include("Our new office", "We raised")))
    end
  end
end
