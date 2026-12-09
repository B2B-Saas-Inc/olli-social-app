# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::Icons do
  it "has an icon for every network a page can list" do
    expect(described_class::NETWORKS).to match_array(BioItem::SOCIAL_NETWORKS)
  end

  it "draws each icon as plain markup with no scripts or attributes of its own", :aggregate_failures do
    described_class::NETWORKS.each do |network|
      svg = described_class.svg(network)

      expect(svg).to start_with("<svg ").and end_with("</svg>")
      expect(svg).not_to match(/<script|on\w+=|href=|style=/i)
      expect(svg).to include("<path").or include("<circle").or include("<rect")
    end
  end

  it "puts a readable glyph on every network colour" do
    low = described_class::NETWORKS.select do |network|
      BioPages::Themes.contrast(described_class.brand_color(network), described_class.glyph_on_brand(network)) < 3
    end

    expect(low).to be_empty
  end

  it "falls back for an unknown network or style", :aggregate_failures do
    expect(described_class.svg("myspace")).to include("<circle")
    expect(described_class.style_name("neon")).to eq("outline")
    expect(described_class.label("x")).to eq("X")
  end
end
