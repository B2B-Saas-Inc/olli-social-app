# frozen_string_literal: true

require "rails_helper"

RSpec.describe Studio::TemplateSchema do
  let(:raw) do
    {
      canvas: { width: 1080, height: 1350, background: { type: "solid", color: "#fff" } },
      palette: { primary: "#1d4ed8", text: "not a colour" },
      fonts: { heading: "montserrat", body: "Comic Sans" },
      caption: { text: "  Our launch post  " },
      layers: [
        { id: "Panel 1", type: "shape", shape: "rect", x: 40, y: 40, width: 1000, height: 1270, fill: "palette.primary", field: "panel" },
        { id: "headline", type: "text", x: 80, y: 700, width: 900, height: 300, text: "Ship faster", field: "Headline",
          style: { font: "heading", size: 900, weight: 750, color: "palette.text", align: "middle" } },
        { id: "photo", type: "image", x: 80, y: 80, width: 900, height: 560, field: "photo", fit: "stretch",
          asset_id: "not-a-uuid", brand: "logo" },
        { id: "headline", type: "text", x: 9_999_999, y: -10, width: 10, height: 10, text: "Second", field: "caption" },
        { type: "video", x: 0, y: 0 }
      ],
      fields: [{ key: "headline", label: "Big line", max_chars: 40, kind: "image" }, { key: "orphan", label: "Nothing shows me" }]
    }
  end

  describe ".normalize" do
    subject(:definition) { described_class.normalize(raw) }

    it "keeps a definition the editor can draw" do
      expect(definition["schema_version"]).to eq(1)
      expect(definition["canvas"]).to include("width" => 1080, "height" => 1350)
      expect(definition["canvas"]["background"]).to eq("type" => "solid", "color" => "#FFFFFF")
      expect(definition["layers"].pluck("type")).to eq(%w[shape text image text])
    end

    it "falls back to the default for a bad colour and to Inter for an unknown font" do
      expect(definition["palette"]).to include("primary" => "#1D4ED8", "text" => "#0F172A")
      expect(definition["fonts"]).to eq("heading" => "Montserrat", "body" => "Inter")
    end

    it "clamps numbers and picks allowed values" do
      headline = definition["layers"][1]
      expect(headline["style"]).to include("size" => 400, "weight" => 800, "align" => "left")
      expect(definition["layers"][3]["x"]).to eq(2160)
    end

    it "makes layer ids unique and safe" do
      expect(definition["layers"].pluck("id")).to eq(%w[panel-1 headline photo headline-2])
    end

    it "never gives a shape a field and drops an image id that is not a uuid" do
      expect(definition["layers"][0]).not_to have_key("field")
      expect(definition["layers"][2]).not_to have_key("asset_id")
      expect(definition["layers"][2]).to include("fit" => "cover", "brand" => "logo")
    end

    it "binds fields to the layers that show them, keeping the listed label" do
      keys = definition["fields"].pluck("key")
      expect(keys).to eq(%w[headline photo caption_text caption])
      headline = definition["fields"].first
      expect(headline).to include("label" => "Big line", "kind" => "text", "max_chars" => 40)
      expect(definition["fields"].find { |f| f["key"] == "photo" }).to include("kind" => "image")
      expect(definition["fields"].last).to include("kind" => "long_text")
    end

    it "reserves caption for the post copy" do
      expect(definition["caption"]).to eq("text" => "Our launch post", "field" => "caption")
      expect(definition["layers"][3]["field"]).to eq("caption_text")
    end

    it "refuses a template with nothing to draw" do
      expect { described_class.normalize(layers: [{ type: "video" }]) }.to raise_error(described_class::Invalid)
      expect { described_class.normalize("text") }.to raise_error(described_class::Invalid)
    end

    it "caps the number of layers" do
      many = { layers: Array.new(60) { |i| { type: "shape", id: "s#{i}" } } }
      expect(described_class.normalize(many)["layers"].size).to eq(described_class::MAX_LAYERS)
    end

    it "gives the same result when run twice" do
      expect(described_class.normalize(definition)).to eq(definition)
    end
  end

  describe ".canvas_size_for" do
    it "snaps to the nearest social size" do
      expect(described_class.canvas_size_for(800, 1000)).to eq([1080, 1350])
      expect(described_class.canvas_size_for(1000, 990)).to eq([1080, 1080])
      expect(described_class.canvas_size_for(1910, 1000)).to eq([1200, 628])
    end
  end

  describe ".normalize_values" do
    let(:definition) { described_class.normalize(raw) }

    it "keeps the template's fields only, cuts text to length and checks image ids" do
      id = SecureRandom.uuid
      values = described_class.normalize_values(definition,
                                                "headline" => "x" * 100, "photo" => { "asset_id" => id },
                                                "stranger" => "no", "caption" => { "asset_id" => id })
      expect(values).to eq("headline" => "x" * 40, "photo" => { "asset_id" => id })
    end

    it "drops an image value that is not an asset id" do
      expect(described_class.normalize_values(definition, "photo" => { "asset_id" => "../etc" })).to eq({})
    end
  end
end
