# frozen_string_literal: true

require "rails_helper"

RSpec.describe BioPages::Fonts do
  it "names the font first, then a relative every device has", :aggregate_failures do
    expect(described_class.stack("Playfair Display")).to start_with('"Playfair Display",Georgia')
    expect(described_class.stack("Inter")).to start_with('"Inter",system-ui')
    expect(described_class.stack("Bebas Neue")).to include("Impact")
  end

  it "never puts anything but a known font into a style sheet", :aggregate_failures do
    expect(described_class.stack("x; } body{display:none")).to eq(described_class::SANS)
    expect(described_class.stack(nil)).to eq(described_class::SANS)
  end

  it "covers every font Studio offers" do
    expect(Studio::TemplateSchema::FONTS.map { |font| described_class.stack(font) }).to all(include(","))
  end
end
