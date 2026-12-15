# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::Themes do
  # WCAG AA for normal text is 4.5:1.
  described_class::PRESETS.each do |name, colors|
    it "keeps #{name} readable", :aggregate_failures do
      expect(described_class.contrast(colors[:text], colors[:bg])).to be >= 4.5
      expect(described_class.contrast(colors[:muted], colors[:bg])).to be >= 4.5
      expect(described_class.contrast(colors[:button_text], colors[:button_bg])).to be >= 4.5
      expect(described_class.contrast(colors[:highlight_text], colors[:highlight_bg])).to be >= 4.5
    end
  end

  def effective_fill(button, colors)
    button[:fill] == "transparent" ? colors[:bg] : button[:fill]
  end

  described_class::PRESETS.each do |name, colors|
    described_class::BUTTON_STYLES.each do |style|
      it "keeps #{style} buttons readable in #{name}" do
        button = described_class.button(colors, style)

        expect(described_class.contrast(button[:text], effective_fill(button, colors))).to be >= 4.5
      end
    end
  end

  describe ".highlight" do
    def against(colors, style)
      %w[solid shadow].include?(style) ? colors[:button_bg] : colors[:bg]
    end

    described_class::PRESETS.each do |name, colors|
      described_class::BUTTON_STYLES.each do |style|
        it "makes a highlighted #{style} link in #{name} readable and different from the others", :aggregate_failures do
          look = described_class.highlight(colors, style)

          expect(described_class.contrast(look[:text], look[:fill])).to be >= 4.5
          expect(described_class.contrast(look[:fill], against(colors, style))).to be >= 2
        end
      end
    end

    it "falls back to the text colour when the accent is the button colour" do
      colors = described_class.from_palette("primary" => "#EE7755", "accent" => "#EE7755", "background" => "#F5F1EA", "text" => "#222222")

      expect(described_class.highlight(colors, "solid")[:fill]).to eq("#222222")
    end

    it "stays different from an ordinary button for 300 random palettes" do
      random = Random.new(7)
      300.times do
        palette = Studio::TemplateSchema::PALETTE_KEYS.index_with { format("#%06X", random.rand(0x1000000)) }
        colors = described_class.from_palette(palette)
        described_class::BUTTON_STYLES.each do |style|
          look = described_class.highlight(colors, style)
          expect(described_class.contrast(look[:fill], against(colors, style))).to be >= 2
          expect(described_class.contrast(look[:text], look[:fill])).to be >= 4.5
        end
      end
    end
  end

  describe "the brand palette" do
    def readable?(colors)
      [%i[text bg], %i[muted bg], %i[button_text button_bg], %i[highlight_text highlight_bg]].all? do |fore, back|
        described_class.contrast(colors[fore], colors[back]) >= 4.5
      end
    end

    def random_palette(random)
      Studio::TemplateSchema::PALETTE_KEYS.index_with { format("#%06X", random.rand(0x1000000)) }
    end

    it "reads the default palette well" do
      colors = described_class.from_palette(Studio::TemplateSchema::DEFAULT_PALETTE)

      expect(readable?(colors)).to be(true)
    end

    it "stays readable and keeps its buttons readable whatever colours a brand picks" do
      random = Random.new(42)
      failures = Array.new(300) { random_palette(random) }.reject do |palette|
        colors = described_class.from_palette(palette)
        readable?(colors) && described_class::BUTTON_STYLES.all? do |style|
          button = described_class.button(colors, style)
          described_class.contrast(button[:text], effective_fill(button, colors)) >= 4.5
        end
      end

      expect(failures).to be_empty
    end

    it "keeps the brand's own colours when they already read well" do
      colors = described_class.from_palette("background" => "#FFFFFF", "text" => "#102030", "primary" => "#0B3D91",
                                            "secondary" => "#000000", "accent" => "#F59E0B")

      expect(colors).to include(bg: "#FFFFFF", text: "#102030", button_bg: "#0B3D91", button_text: "#FFFFFF",
                                highlight_bg: "#F59E0B")
    end

    it "swaps text the brand chose that cannot be read" do
      colors = described_class.from_palette("background" => "#FFFFFF", "text" => "#EEEEEE", "primary" => "#2563EB",
                                            "accent" => "#F59E0B")

      expect(colors[:text]).to eq("#000000")
    end

    it "accepts short and eight-digit colours, and ignores junk", :aggregate_failures do
      expect(described_class.hex6("#abc", "#000000")).to eq("#AABBCC")
      expect(described_class.hex6("#11223344", "#000000")).to eq("#112233")
      expect(described_class.hex6("red; }", "#000000")).to eq("#000000")
    end

    it "is only drawn from the kit once there is one", :aggregate_failures do
      expect(described_class.colors("brand")).to eq(described_class::PRESETS["light"])
      expect(described_class.colors("brand", palette: { "background" => "#101010", "text" => "#FFFFFF" })[:bg]).to eq("#101010")
    end
  end

  it "knows the button styles", :aggregate_failures do
    expect(described_class::BUTTON_STYLES).to eq(%w[solid outline soft shadow])
    expect(described_class.button_style_name("neon")).to eq("solid")
    expect(described_class.preset?("brand")).to be(true)
  end

  it "falls back to the default for an unknown preset" do
    expect(described_class.preset_name("neon")).to eq("light")
    expect(described_class.radius("nope")).to eq("14px")
  end
end
