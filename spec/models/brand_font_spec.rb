# frozen_string_literal: true

require "rails_helper"

RSpec.describe BrandFont do
  let(:workspace) { create(:workspace) }

  describe ".detect_format" do
    it "knows each font format by its first bytes, and nothing else", :aggregate_failures do
      expect(described_class.detect_format(StringIO.new("wOF2rest"))).to eq("woff2")
      expect(described_class.detect_format(StringIO.new("wOFFrest"))).to eq("woff")
      expect(described_class.detect_format(StringIO.new("OTTOrest"))).to eq("otf")
      expect(described_class.detect_format(StringIO.new("\x00\x01\x00\x00rest".b))).to eq("ttf")
      expect(described_class.detect_format(StringIO.new("\x89PNG\r\n".b))).to be_nil
      expect(described_class.detect_format(StringIO.new(""))).to be_nil
    end

    it "leaves the file where it found it" do
      io = StringIO.new("wOF2rest")
      described_class.detect_format(io)

      expect(io.read).to eq("wOF2rest")
    end
  end

  it "is valid from the factory" do
    expect(build(:brand_font, workspace: workspace)).to be_valid
  end

  it "needs a file", :aggregate_failures do
    font = described_class.new(workspace: workspace, family: "Acme", file_format: "ttf")

    expect(font).not_to be_valid
    expect(font.errors[:file]).to be_present
  end

  it "keeps to a workspace's limit of files" do
    stub_const("BrandFont::MAX_PER_WORKSPACE", 1)
    create(:brand_font, workspace: workspace)

    expect(build(:brand_font, workspace: workspace, weight: 700)).not_to be_valid
  end

  it "lets two workspaces upload the same family and weight" do
    create(:brand_font, workspace: create(:workspace))

    expect(build(:brand_font, workspace: workspace)).to be_valid
  end

  it "names its file after the face" do
    expect(build(:brand_font, family: "Acme Sans", weight: 700, style: "italic", file_format: "woff2").filename)
      .to eq("acme-sans-700-italic.woff2")
  end
end
