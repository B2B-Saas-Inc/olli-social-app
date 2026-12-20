# frozen_string_literal: true

require "rails_helper"

RSpec.describe Figma::FrameLayers do
  def box(left, top, width, height) = { "x" => left, "y" => top, "width" => width, "height" => height }
  def solid(red, green, blue, **extra) = { "type" => "SOLID", "color" => { "r" => red, "g" => green, "b" => blue, "a" => 1 } }.merge(extra)

  def text_node(id, name, characters, bounds, **style)
    { "id" => id, "name" => name, "type" => "TEXT", "characters" => characters, "absoluteBoundingBox" => bounds,
      "fills" => [solid(0, 0, 0)],
      "style" => { "fontFamily" => "Poppins", "fontSize" => 80, "fontWeight" => 700, "lineHeightPx" => 88,
                   "textAlignHorizontal" => "LEFT", "textAlignVertical" => "TOP" }.merge(style.stringify_keys) }
  end

  let(:children) do
    [
      { "id" => "1:2", "name" => "Panel", "type" => "RECTANGLE", "absoluteBoundingBox" => box(100, 200, 1080, 300),
        "fills" => [solid(1, 0, 0)], "cornerRadius" => 24 },
      { "id" => "1:3", "name" => "Photo", "type" => "RECTANGLE", "absoluteBoundingBox" => box(180, 560, 400, 400),
        "fills" => [{ "type" => "IMAGE", "imageRef" => "ref-1", "scaleMode" => "FILL" }] },
      { "id" => "1:4", "name" => "Icon", "type" => "VECTOR", "absoluteBoundingBox" => box(900, 300, 64, 64),
        "absoluteRenderBounds" => box(898, 298, 68, 68), "fills" => [solid(1, 1, 1)] },
      { "id" => "1:5", "name" => "Hidden", "type" => "RECTANGLE", "visible" => false, "absoluteBoundingBox" => box(100, 200, 10, 10),
        "fills" => [solid(0, 0, 0)] },
      { "id" => "1:6", "name" => "Card", "type" => "FRAME", "opacity" => 0.5, "absoluteBoundingBox" => box(180, 1000, 920, 200),
        "fills" => [], "children" => [text_node("1:7", "Headline", "We raised", box(200, 1020, 600, 176), textCase: "UPPER")] },
      text_node("1:8", "Headline", "Twice", box(200, 260, 300, 88))
    ]
  end
  let(:frame) do
    { "id" => "1:1", "name" => "Launch post", "type" => "FRAME", "absoluteBoundingBox" => box(100, 200, 1080, 1080),
      "fills" => [solid(1, 1, 1)], "children" => children }
  end
  let(:plan) { described_class.new(frame).call }
  let(:layers) { plan.definition["layers"].index_by { |layer| layer["name"] } }

  it "sets the canvas to the frame, with its background" do
    expect(plan.definition["canvas"]).to eq("width" => 1080, "height" => 1080, "background" => { "type" => "solid", "color" => "#FFFFFF" })
  end

  it "keeps a plainly filled rectangle as a shape, placed inside the frame" do
    expect(layers["Panel"]).to include("type" => "shape", "shape" => "rect", "fill" => "#FF0000", "radius" => 24.0,
                                       "x" => 0.0, "y" => 0.0, "width" => 1080.0, "height" => 300.0)
  end

  it "makes a picture-filled rectangle an image field and asks for its picture", :aggregate_failures do
    expect(layers["Photo"]).to include("type" => "image", "fit" => "cover", "field" => "photo")
    expect(plan.fills).to eq(layers["Photo"]["id"] => "ref-1")
  end

  it "has Figma draw what Studio has no layer for, placed where its ink is", :aggregate_failures do
    expect(layers["Icon"]).to include("type" => "image", "x" => 798.0, "y" => 98.0, "width" => 68.0)
    expect(layers["Icon"]).not_to have_key("field")
    expect(plan.renders).to eq(layers["Icon"]["id"] => "1:4")
  end

  it "keeps text as text, each a field of its own, carrying its group's opacity", :aggregate_failures do
    texts = plan.definition["layers"].select { |layer| layer["type"] == "text" }

    expect(texts.pluck("text")).to eq(["We raised", "Twice"])
    expect(texts.pluck("field")).to eq(%w[headline headline_2])
    expect(texts.first).to include("opacity" => 0.5, "y" => 820.0)
    expect(texts.first["style"]).to include("font" => "Poppins", "size" => 80.0, "weight" => 700, "line_height" => 1.1,
                                            "transform" => "uppercase", "max_lines" => 2, "color" => "#000000")
    expect(plan.definition["fields"].pluck("key", "kind")).to eq([%w[photo image], %w[headline text], %w[headline_2 text]])
  end

  context "with feed tokens written in the frame" do
    let(:children) do
      [
        text_node("2:1", "{{title}}", "{{title}}", box(200, 260, 800, 176)),
        text_node("2:2", "Byline", "By {{author}} · {{published_at}}", box(200, 480, 800, 60)),
        text_node("2:3", "Summary {{description}}", "A short summary of the article.", box(200, 560, 800, 120)),
        text_node("2:4", "Price", "{{price}}", box(200, 700, 300, 60)),
        { "id" => "2:5", "name" => "{{image}}", "type" => "RECTANGLE", "absoluteBoundingBox" => box(180, 800, 400, 400),
          "fills" => [{ "type" => "IMAGE", "imageRef" => "ref-1", "scaleMode" => "FILL" }] }
      ]
    end
    let(:by_field) { plan.definition["layers"].index_by { |layer| layer["field"] } }

    it "binds text that names a feed token and shows a readable sample in its place", :aggregate_failures do
      expect(by_field["title"]).to include("bind" => "{{title}}", "text" => "Title", "name" => "Title")
      expect(by_field["byline"]).to include("bind" => "By {{author}} · {{published_at}}", "text" => "By Author · Date")
    end

    it "binds a layer whose name carries the token and keeps its words" do
      expect(by_field["summary_description"]).to include("bind" => "Summary {{description}}", "text" => "A short summary of the article.")
    end

    it "binds a picture named for the item's picture" do
      expect(by_field["image"]).to include("type" => "image", "bind" => "{{image}}", "placeholder" => "Image")
    end

    it "leaves a token the feed does not have as plain words to fill in", :aggregate_failures do
      expect(by_field["price"]).to include("text" => "{{price}}")
      expect(by_field["price"]).not_to have_key("bind")
    end

    it "gives a template the schema keeps bound", :aggregate_failures do
      definition = Studio::TemplateSchema.normalize(plan.definition)

      expect(definition["layers"].pluck("bind")).to eq(["{{title}}", "By {{author}} · {{published_at}}", "Summary {{description}}", nil, "{{image}}"])
      expect(definition["fields"].pluck("label")).to eq(["Title", "Byline", "Summary Description", "Price", "Image"])
    end
  end

  it "leaves out what is hidden" do
    expect(layers).not_to have_key("Hidden")
  end

  it "gives a result the template schema accepts whole" do
    definition = Studio::TemplateSchema.normalize(plan.definition)

    expect(definition["layers"].size).to eq(5)
  end

  it "draws a small frame larger, text and all" do
    small = frame.merge("absoluteBoundingBox" => box(0, 0, 540, 540),
                        "children" => [text_node("2:1", "Title", "Hi", box(20, 20, 200, 44), fontSize: 40, lineHeightPx: 44)])
    plan = described_class.new(small).call

    expect(plan.definition["canvas"]).to include("width" => 1080, "height" => 1080)
    expect(plan.definition["layers"].sole).to include("x" => 40.0, "y" => 40.0, "height" => 88.0)
    expect(plan.definition["layers"].sole["style"]).to include("size" => 80.0)
  end

  it "flattens text-free groups when a frame has more layers than a template holds", :aggregate_failures do
    dots = Array.new(45) do |i|
      { "id" => "9:#{i}", "name" => "Dot", "type" => "ELLIPSE", "absoluteBoundingBox" => box(100 + i, 200, 10, 10), "fills" => [solid(0, 0, 1)] }
    end
    group = { "id" => "8:1", "name" => "Pattern", "type" => "GROUP", "absoluteBoundingBox" => box(100, 200, 60, 10), "children" => dots }
    plan = described_class.new(frame.merge("children" => [group, text_node("8:2", "Title", "Hi", box(200, 400, 300, 88))])).call

    expect(plan.definition["layers"].pluck("name")).to eq(%w[Pattern Title])
    expect(plan.renders.values).to eq(["8:1"])
  end

  it "says so when even that is too many" do
    dots = Array.new(45) do |i|
      { "id" => "9:#{i}", "name" => "Dot", "type" => "ELLIPSE", "absoluteBoundingBox" => box(100 + i, 200, 10, 10), "fills" => [solid(0, 0, 1)] }
    end

    expect { described_class.new(frame.merge("children" => dots)).call }
      .to raise_error(Studio::TemplateSchema::Invalid, /45 layers/)
  end
end
