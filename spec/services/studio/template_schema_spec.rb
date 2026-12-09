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

  describe "binding layers to RSS items" do
    let(:bound) do
      described_class.normalize(
        canvas: { width: 1080, height: 1080, safe_area: { top: 120, right: 60, bottom: 9999, left: -5 } },
        caption: { text: "Old", bind: "{{title}} {{link}}" },
        layers: [
          { id: "headline", type: "text", x: 0, y: 0, width: 900, height: 200, text: "Sample", field: "headline",
            bind: "{{ Title }}", if_empty: "vanish" },
          { id: "byline", type: "text", x: 0, y: 300, width: 900, height: 60, text: "By Ann", bind: "By {{author}}",
            if_empty: "hide" },
          { id: "plain", type: "text", x: 0, y: 400, width: 900, height: 60, text: "Fixed", bind: "no tokens here" },
          { id: "photo", type: "image", x: 0, y: 500, width: 900, height: 500, bind: "{{image}}",
            focus: { x: 2, y: "0.25" }, ignore_safe_area: true },
          { id: "logo", type: "image", x: 0, y: 0, width: 100, height: 100, bind: "{{title}}" },
          { id: "bar", type: "shape", x: 0, y: 0, width: 10, height: 10, bind: "{{title}}" }
        ]
      )
    end

    def layer(id) = bound["layers"].find { |l| l["id"] == id }

    it "keeps text bindings that contain a token" do
      expect(layer("headline")).to include("bind" => "{{ Title }}", "if_empty" => "sample")
      expect(layer("byline")).to include("bind" => "By {{author}}", "if_empty" => "hide")
      expect(layer("plain")).not_to include("bind", "if_empty")
      expect(bound["caption"]).to include("bind" => "{{title}} {{link}}")
    end

    it "binds pictures only on image layers, with the picture token" do
      expect(layer("photo")).to include("bind" => "{{image}}", "ignore_safe_area" => true)
      expect(layer("logo")).not_to include("bind")
      expect(layer("bar")).not_to include("bind")
    end

    it "gives every bound layer a field so feed values go through the form" do
      expect(layer("byline")["field"]).to eq("byline")
      expect(layer("photo")["field"]).to eq("photo")
      expect(bound["fields"].to_h { |f| [f["key"], f["kind"]] })
        .to include("headline" => "text", "byline" => "text", "photo" => "image")
    end

    it "clamps the focal point and the safe area" do
      expect(layer("photo")["focus"]).to eq("x" => 1, "y" => 0.25)
      expect(bound["canvas"]["safe_area"]).to eq("top" => 120, "right" => 60, "bottom" => 539, "left" => 0)
    end

    it "leaves out a safe area of zero and stays the same when run twice" do
      none = described_class.normalize(canvas: { safe_area: { top: 0 } }, layers: [{ type: "text", text: "a" }])
      expect(none["canvas"]).not_to have_key("safe_area")
      expect(described_class.normalize(bound)).to eq(bound)
    end
  end

  describe "sizes" do
    let(:square) do
      {
        canvas: { width: 1080, height: 1080 },
        layers: [
          { id: "headline", type: "text", x: 60, y: 600, width: 960, height: 300, text: "Ship faster", field: "headline" },
          { id: "photo", type: "image", x: 0, y: 0, width: 1080, height: 540, field: "photo" }
        ]
      }
    end

    def size(width, height, layers = [{ id: "headline", type: "text", x: 60, y: 900, width: 960, height: 300, text: "Ship", field: "headline" }])
      { canvas: { width: width, height: height }, layers: layers }
    end

    it "keeps each other standard shape once, with its own canvas and layers" do
      definition = described_class.normalize(square.merge(sizes: [size(1080, 1920), size(1920, 1080), size(1600, 900)]))

      expect(definition["sizes"].pluck("key")).to eq(%w[9:16 16:9])
      story = definition["sizes"].first
      expect(story["canvas"]).to include("width" => 1080, "height" => 1920)
      expect(story["layers"].sole).to include("id" => "headline", "y" => 900, "field" => "headline")
      expect(definition["layers"].pluck("id")).to eq(%w[headline photo])
    end

    it "drops the main design's own shape, other shapes and sizes without layers" do
      definition = described_class.normalize(square.merge(sizes: [size(1080, 1080), size(1200, 628), size(1080, 1350, []), "x"]))

      expect(definition).not_to have_key("sizes")
    end

    it "keeps a field while any size shows it" do
      kicker = { id: "kicker", type: "text", x: 60, y: 300, width: 960, height: 80, text: "NEW", field: "kicker" }
      definition = described_class.normalize(square.merge(sizes: [size(1080, 1920, [kicker])],
                                                          fields: [{ key: "kicker", label: "Kicker" }]))

      expect(definition["fields"].pluck("key")).to eq(%w[headline photo kicker])
      expect(definition["fields"].last).to include("label" => "Kicker", "kind" => "text")
    end

    it "gives a bound layer in a size the field its main counterpart has" do
      bound = { id: "headline", type: "text", x: 60, y: 900, width: 960, height: 300, text: "Ship", bind: "{{title}}" }
      definition = described_class.normalize(square.merge(sizes: [size(1080, 1920, [bound])]))

      expect(definition["sizes"].first["layers"].sole["field"]).to eq("headline")
    end

    it "shows a layer whose field is the other kind as fixed design" do
      text_on_photo = { id: "photo", type: "text", x: 0, y: 0, width: 500, height: 100, text: "Not a photo", field: "photo" }
      definition = described_class.normalize(square.merge(sizes: [size(1080, 1920, [text_on_photo])]))

      expect(definition["sizes"].first["layers"].sole).not_to have_key("field")
      expect(definition["layers"].last["field"]).to eq("photo")
    end

    it "lists pictures used in any size" do
      id = SecureRandom.uuid
      logo = { id: "logo", type: "image", x: 0, y: 0, width: 100, height: 100, asset_id: id }
      definition = described_class.normalize(square.merge(sizes: [size(1920, 1080, [logo])]))

      expect(described_class.asset_ids(definition)).to eq([id])
    end

    it "knows the standard shapes within 2%" do
      expect(described_class.shape_key(1600, 900)).to eq("16:9")
      expect(described_class.shape_key(1080, 1350)).to eq("4:5")
      expect(described_class.shape_key(1200, 628)).to be_nil
      expect(described_class.shape_key(0, 100)).to be_nil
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

    it "takes an RSS item's picture by id and a hidden marker on any field" do
      id = SecureRandom.uuid
      values = described_class.normalize_values(definition, "photo" => { "feed_item_id" => id, "asset_id" => "x" },
                                                            "headline" => { "hidden" => true })
      expect(values).to eq("photo" => { "feed_item_id" => id }, "headline" => { "hidden" => true })
      expect(described_class.feed_item_ids(values)).to eq([id])
    end

    it "drops an image value that is not an asset id" do
      expect(described_class.normalize_values(definition, "photo" => { "asset_id" => "../etc" })).to eq({})
    end
  end
end
