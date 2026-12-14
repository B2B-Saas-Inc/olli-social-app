# frozen_string_literal: true

require "rails_helper"

RSpec.describe Studio::ServerRender do
  let(:user) { create(:user) }
  let(:workspace) { create(:workspace, owner: user) }
  let(:canvas) { { "width" => 1080, "height" => 1080, "background" => { "type" => "solid", "color" => "#FFFFFF" } } }
  let(:layers) { [] }
  let(:definition) { { "canvas" => canvas, "layers" => layers } }
  let(:template) do
    workspace.studio_templates.create!(name: "Article card", status: "ready", created_by: user,
                                       definition: Studio::TemplateSchema.normalize(definition))
  end
  let(:renderer) { described_class.new(template: template) }

  def text_layer(attrs = {})
    { "id" => "t", "type" => "text", "x" => 100, "y" => 100, "width" => 400, "height" => 200, "text" => "Hello",
      "style" => { "font" => "Inter", "size" => 40, "color" => "#000000", "vertical_align" => "top" }.merge(attrs.delete("style") || {}) }
      .merge(attrs)
  end

  def decode(file)
    Vips::Image.new_from_buffer(file[:io].string, "")
  end

  RSpec::Matchers.define :be_colour do |expected|
    match { |actual| actual.zip(expected).all? { |a, e| (a - e).abs <= 6 } }
    failure_message { |actual| "expected #{actual} to be close to #{expected}" }
  end

  def pixel(file, col, row)
    decode(file).getpoint(col, row).first(3).map(&:round)
  end

  # The box around everything that is not white.
  def ink_box(file)
    left, top, width, height = decode(file).colourspace(:b_w).find_trim(threshold: 40, background: [255])
    { left: left, top: top, right: left + width, bottom: top + height, width: width, height: height }
  end

  def library_image(bytes, name: "Photo")
    asset = workspace.assets.build(uploaded_by_id: user.id, asset_type: :image, name: name)
    asset.file.attach(io: StringIO.new(bytes), filename: "photo.png", content_type: "image/png")
    asset.save!
    asset
  end

  # Left half red, right half blue.
  def halves_png
    red = Vips::Image.black(100, 100, bands: 3).new_from_image([255, 0, 0])
    blue = Vips::Image.black(100, 100, bands: 3).new_from_image([0, 0, 255])
    red.join(blue, :horizontal).copy(interpretation: :srgb).pngsave_buffer
  end

  describe "#call" do
    let(:layers) { [text_layer] }

    it "makes the main design first, then each other standard shape, as JPEGs" do
      files = renderer.call(values: {})

      expect(files.pluck(:size)).to eq(%w[1:1 4:5 9:16 16:9])
      expect(files.map { |f| [f[:width], f[:height]] }).to eq([[1080, 1080], [1080, 1350], [1080, 1920], [1920, 1080]])
      expect(files).to all(include(content_type: "image/jpeg", filename: a_string_ending_with(".jpg")))
      expect(files.map { |f| f[:io].string.byteslice(0, 2) }).to all(eq("\xFF\xD8".b))
      expect(files.map { |f| decode(f).width }).to eq(files.pluck(:width))
    end

    context "when the main design is not a standard shape" do
      let(:canvas) { { "width" => 1200, "height" => 628, "background" => { "type" => "solid", "color" => "#FFFFFF" } } }

      it "keeps it first as the original, then makes all four shapes" do
        files = renderer.call(values: {})

        expect(files.pluck(:size)).to eq(%w[main 1:1 4:5 9:16 16:9])
        expect([files.first[:width], files.first[:height]]).to eq([1200, 628])
      end
    end

    context "with a gradient background" do
      let(:canvas) do
        { "width" => 1080, "height" => 1080, "background" => { "type" => "gradient", "colors" => %w[#000000 #FFFFFF], "angle" => 90 } }
      end
      let(:layers) { [{ "id" => "s", "type" => "shape", "shape" => "rect", "x" => 0, "y" => 0, "width" => 10, "height" => 10, "fill" => "#FF0000" }] }

      it "runs from the first colour to the last along the angle" do
        file = renderer.call.first

        expect(pixel(file, 20, 500).first).to be < 10
        expect(pixel(file, 540, 500).first).to be_within(8).of(128)
        expect(pixel(file, 1060, 500).first).to be > 245
      end
    end
  end

  describe "text layers" do
    let(:long) { "A headline that is far too long to fit in this box at its design size and so must shrink" }

    context "when the words do not fit at the design size" do
      let(:layers) { [text_layer("text" => long, "style" => { "size" => 80, "min_size" => 20, "line_height" => 1.2 })] }

      it "shrinks them to fit inside the box" do
        box = ink_box(renderer.call.first)

        expect(box[:left]).to be >= 100
        expect(box[:right]).to be <= 500
        expect(box[:bottom]).to be <= 300
        expect(box[:height]).to be > 60
      end
    end

    context "when the words do not fit even at min_size and max_lines is 2" do
      let(:layers) { [text_layer("text" => long * 3, "style" => { "size" => 40, "min_size" => 36, "max_lines" => 2, "height" => 200 })] }

      it "cuts after the second line" do
        box = ink_box(renderer.call.first)

        expect(box[:height]).to be < (36 * 1.2 * 2) + 12
        expect(box[:bottom]).to be < 100 + (36 * 1.2 * 2) + 12
      end
    end

    context "with a highlight, uppercase and right alignment" do
      let(:layers) do
        [text_layer("text" => "hi", "style" => { "transform" => "uppercase", "align" => "right", "background" => "#00FF00", "size" => 60 })]
      end

      it "draws the highlight behind the words and sets them against the right edge" do
        file = renderer.call.first

        expect(pixel(file, 110, 110)).to be_colour([0, 255, 0])
        expect(ink_box(file)).to include(right: be_within(8).of(500))
      end
    end

    context "with a palette colour and a font the server does not have" do
      let(:definition) do
        { "canvas" => canvas, "palette" => { "text" => "#FF0000" },
          "layers" => [text_layer("text" => "MMM", "style" => { "color" => "palette.text", "size" => 120 })] }
      end

      it "draws in the palette's colour with Inter" do
        template.definition["layers"].first["style"]["font"] = "Comic Sans"
        picture = decode(renderer.call.first).extract_area(100, 100, 300, 120)
        red, green, blue = picture.bandsplit

        expect(red.max).to be > 240
        expect((green - 0).min).to be < 20
        expect(blue.min).to be < 20
        expect(picture.avg).to be < 255
      end
    end
  end

  describe "brand kit fonts" do
    let(:definition) do
      { "canvas" => canvas, "layers" => [text_layer("text" => "MM", "style" => { "font" => "heading", "size" => 80 })] }
    end

    before { template.update!(use_brand_kit: true) }

    def ink_width
      ink_box(described_class.new(template: template.reload).call.first)[:width]
    end

    it "draws in a font the workspace uploaded, by the name inside its file", :aggregate_failures do
      BrandKit.new(workspace).update!(fonts: { heading: "Inter" })
      inter = ink_width

      create(:brand_font, workspace: workspace, family: "Acme Display")
      kit = BrandKit.new(workspace).update!(fonts: { heading: "Acme Display" })
      names = described_class::BrandFontFiles.prepare(workspace, kit["font_sources"])

      expect(names).to eq("Acme Display" => "Bebas Neue")
      expect(ink_width).to be < inter * 0.75 # Bebas Neue is a condensed face
    end

    it "draws a Google font it has no copy of yet in Inter, and fetches the copy" do
      kit = nil
      expect { kit = BrandKit.new(workspace).update!(fonts: { heading: "Lora" }) }
        .to have_enqueued_job(BrandFonts::GoogleFilesJob).with("Lora")

      expect(described_class::BrandFontFiles.prepare(workspace, kit["font_sources"])).to eq({})
    end
  end

  describe "layout" do
    def layout(text, style, width: 100, height: 100)
      described_class::TextLayout.new(text: text, style: style.merge("line_height" => 1, "letter_spacing" => 0), width: width,
                                      height: height) do |t, size|
        t.length * size
      end.call
    end

    it "wraps words, shrinks to the largest size that fits, and only then cuts with an ellipsis" do
      style = { "size" => 20, "min_size" => 10, "max_lines" => 0 }

      expect(layout("aaa bbb", style, width: 100).lines).to eq(%w[aaa bbb]) # 7 chars * 20 > 100
      shrunk = layout("aaaa bbbb cccc dddd", style, width: 100, height: 40)
      expect(shrunk.font_size).to be_between(10, 20)
      expect(shrunk).to have_attributes(truncated: false)
      expect(shrunk.lines.size * shrunk.line_height).to be <= 40.5
    end

    it "cuts the last line at max_lines with an ellipsis" do
      result = layout("aaaa bbbb cccc dddd eeee", { "size" => 10, "min_size" => 10, "max_lines" => 2 }, width: 50)

      expect(result.lines.size).to eq(2)
      expect(result.lines.last).to end_with("…")
      expect(result.truncated).to be(true)
    end
  end

  describe "image layers" do
    let(:photo) { library_image(halves_png) }
    let(:image) do
      { "id" => "i", "type" => "image", "x" => 100, "y" => 100, "width" => 100, "height" => 100, "fit" => "cover",
        "asset_id" => photo.id }
    end
    let(:layers) { [image] }

    it "covers the box with the middle of the picture by default" do
      file = renderer.call.first

      expect(pixel(file, 120, 150)).to be_colour([255, 0, 0])
      expect(pixel(file, 180, 150)).to be_colour([0, 0, 255])
      expect(pixel(file, 90, 150)).to be_colour([255, 255, 255])
    end

    it "keeps the focus point in view when it crops" do
      template.update!(definition: Studio::TemplateSchema.normalize(
        definition.merge("layers" => [image.merge("width" => 50, "focus" => { "x" => 0, "y" => 0.5 })])
      ))

      expect(pixel(renderer.call.first, 140, 150)).to be_colour([255, 0, 0])
    end

    it "contains the picture inside the box" do
      template.update!(definition: Studio::TemplateSchema.normalize(
        definition.merge("layers" => [image.merge("fit" => "contain", "width" => 200, "height" => 200)])
      ))

      file = renderer.call.first

      expect(pixel(file, 150, 120)).to be_colour([255, 255, 255])
      expect(pixel(file, 150, 200)).to be_colour([255, 0, 0])
      expect(pixel(file, 250, 200)).to be_colour([0, 0, 255])
    end

    it "draws nothing for a picture that is not in this workspace" do
      other = create(:workspace)
      stranger = other.assets.build(uploaded_by_id: other.owner.id, asset_type: :image, name: "x")
      stranger.file.attach(io: StringIO.new(halves_png), filename: "x.png", content_type: "image/png")
      stranger.save!
      template.update!(definition: Studio::TemplateSchema.normalize(definition.merge("layers" => [image.merge("asset_id" => stranger.id)])))

      expect(pixel(renderer.call.first, 150, 150)).to be_colour([255, 255, 255])
    end
  end

  describe "shape layers" do
    let(:layers) do
      [
        { "id" => "r", "type" => "shape", "shape" => "rect", "x" => 100, "y" => 100, "width" => 200, "height" => 100, "fill" => "#FF0000",
          "radius" => 40, "stroke" => { "color" => "#0000FF", "width" => 10 } },
        { "id" => "e", "type" => "shape", "shape" => "ellipse", "x" => 500, "y" => 100, "width" => 200, "height" => 100, "fill" => "#00FF00",
          "opacity" => 0.5 }
      ]
    end

    it "fills, rounds, strokes and applies opacity" do
      file = renderer.call.first

      expect(pixel(file, 200, 150)).to be_colour([255, 0, 0])
      expect(pixel(file, 101, 101)).to be_colour([255, 255, 255]) # rounded corner
      expect(pixel(file, 200, 100)).to be_colour([0, 0, 255])     # stroke on the edge
      expect(pixel(file, 600, 150)).to be_colour([128, 255, 128])
      expect(pixel(file, 502, 102)).to be_colour([255, 255, 255]) # outside the ellipse
    end
  end

  describe "filling from an RSS item" do
    let(:feed) { workspace.rss_feeds.create!(url: "https://blog.example/feed", name: "The Blog", creator: user) }
    let(:item) do
      workspace.rss_feed_items.create!(rss_feed: feed, guid: "1", url: "https://blog.example/post", title: "Merger approved",
                                       author: "Jane Doe", description: "<p>Two carriers <b>join</b>.</p>",
                                       published_at: Time.utc(2026, 12, 8, 10))
    end
    let(:layers) do
      [
        text_layer("id" => "head", "field" => "headline", "bind" => "{{title}}", "text" => "Sample headline"),
        text_layer("id" => "by", "field" => "byline", "bind" => "{{published_at}} • {{author}}", "text" => "Sample", "y" => 400),
        text_layer("id" => "src", "field" => "source", "bind" => "{{feed_name}}", "text" => "Sample source", "y" => 600),
        text_layer("id" => "tag", "field" => "tag", "bind" => "{{missing_token}}", "if_empty" => "hide", "text" => "Hidden", "y" => 700),
        { "id" => "pic", "type" => "image", "x" => 0, "y" => 800, "width" => 100, "height" => 100, "fit" => "cover", "bind" => "{{image}}",
          "if_empty" => "hide" }
      ]
    end

    it "takes title, date, author and feed name the way the browser's feed fill does" do
      values = renderer.values_for_feed_item(item)

      expect(values).to include("headline" => "Merger approved", "byline" => "Dec 8, 2026 • Jane Doe", "source" => "The Blog",
                                "tag" => { "hidden" => true }, "pic" => { "hidden" => true })
    end

    it "leaves out an author the item does not have, with its separator" do
      item.update!(author: nil)

      expect(renderer.values_for_feed_item(item)["byline"]).to eq("Dec 8, 2026")
    end

    it "uses the item's picture and draws it" do
      item.studio_image.attach(io: StringIO.new(halves_png), filename: "p.png", content_type: "image/png")

      values = renderer.values_for_feed_item(item)
      file = renderer.call(values: values).first

      expect(values["pic"]).to eq("feed_item_id" => item.id)
      expect(pixel(file, 20, 850)).to be_colour([255, 0, 0])
      expect(pixel(file, 80, 850)).to be_colour([0, 0, 255])
    end

    it "cuts text to the field's length" do
      item.update!(title: "word " * 300)

      expect(renderer.values_for_feed_item(item)["headline"].length).to be <= template.fields.find { |f| f["key"] == "headline" }["max_chars"]
    end
  end

  describe "#values_for_item" do
    let(:image_url) { "https://cdn.example/cover.png" }
    let(:layers) do
      [
        text_layer("id" => "head", "field" => "headline", "bind" => "{{title}}", "text" => "Sample headline"),
        text_layer("id" => "sum", "field" => "summary", "bind" => "{{description}}", "text" => "Sample summary", "y" => 300),
        text_layer("id" => "link", "field" => "link", "bind" => "{{link}}", "text" => "example.com", "y" => 500),
        { "id" => "pic", "type" => "image", "x" => 0, "y" => 800, "width" => 100, "height" => 100, "fit" => "cover", "bind" => "{{image}}",
          "if_empty" => "hide" }
      ]
    end

    before do
      allow(Addrinfo).to receive(:getaddrinfo).and_call_original
      allow(Addrinfo).to receive(:getaddrinfo).with("cdn.example", 443, :INET, :STREAM).and_return([Addrinfo.ip("93.184.216.34")])
    end

    it "fills from plain fields and draws a picture fetched from the address" do
      stub_request(:get, image_url).to_return(body: halves_png, headers: { "Content-Type" => "image/png" })

      values = renderer.values_for_item(title: "Launch day", url: "https://example.com/launch", summary: "<p>It <i>shipped</i>.</p>",
                                        image_url: image_url)
      file = renderer.call(values: values).first

      expect(values).to include("headline" => "Launch day", "summary" => "It shipped.", "link" => "https://example.com/launch",
                                "pic" => { "image_url" => image_url })
      expect(pixel(file, 20, 850)).to be_colour([255, 0, 0])
    end

    it "does what the template does for an item with no picture when there is no address" do
      values = renderer.values_for_item(title: "Launch day")

      expect(values["pic"]).to eq("hidden" => true)
      expect(values["summary"]).to eq("Sample summary")
    end

    it "does the same when the picture cannot be fetched or is not a picture" do
      stub_request(:get, image_url).to_return(status: 500)
      expect(renderer.values_for_item(title: "A", image_url: image_url)["pic"]).to eq("hidden" => true)

      stub_request(:get, image_url).to_return(body: "<html>", headers: { "Content-Type" => "image/png" })
      expect(renderer.values_for_item(title: "A", image_url: image_url)["pic"]).to eq("hidden" => true)
    end

    it "refuses addresses on private networks without a request" do
      allow(Addrinfo).to receive(:getaddrinfo).with("cdn.example", 443, :INET, :STREAM).and_return([Addrinfo.ip("10.0.0.5")])

      expect(renderer.values_for_item(title: "A", image_url: image_url)["pic"]).to eq("hidden" => true)
      expect(a_request(:get, image_url)).not_to have_been_made
    end
  end

  describe "saving with Studio::RenderSaver" do
    let(:feed) { workspace.rss_feeds.create!(url: "https://blog.example/feed", name: "The Blog", creator: user) }
    let(:item) do
      workspace.rss_feed_items.create!(rss_feed: feed, guid: "1", url: "https://blog.example/post", title: "Merger approved")
    end
    let(:layers) { [text_layer("field" => "headline", "bind" => "{{title}}", "text" => "Sample headline")] }

    it "takes the rendered hashes as files and keeps a render for the item" do
      values = renderer.values_for_feed_item(item)
      files = renderer.call(values: values)

      result = Studio::RenderSaver.new(template: template, user: user).save!(files: files, values: values, feed_item: item)

      expect(result.render).to have_attributes(rss_feed_item: item, values: { "headline" => "Merger approved" })
      expect(result.asset.file.content_type).to eq("image/jpeg")
      expect(result.asset.sizes.count).to eq(3)
      expect(result.asset.sizes.map { |a| a.file.blob.metadata["width"] }).to contain_exactly(1080, 1080, 1920)
    end

    it "still refuses a result of the wrong shape" do
      files = renderer.call(values: {}).reverse

      expect { Studio::RenderSaver.new(template: template, user: user).save!(files: files, values: {}) }
        .to raise_error(Studio::RenderSaver::Refused)
    end
  end
end
