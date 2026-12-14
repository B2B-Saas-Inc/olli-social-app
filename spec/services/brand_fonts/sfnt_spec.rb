# frozen_string_literal: true

require "rails_helper"

RSpec.describe BrandFonts::Sfnt do
  let(:ttf) { Rails.root.join("spec/fixtures/files/brand_font.ttf").binread }

  it "reads the family name inside a TrueType file" do
    expect(described_class.family(ttf)).to eq("Bebas Neue")
  end

  it "reads the ascent and descent, in em", :aggregate_failures do
    ascent, descent = described_class.metrics(ttf)

    expect(ascent).to be_between(0.5, 1.5)
    expect(descent).to be_between(0, 0.5)
  end

  it "reads a WOFF file's compressed tables" do
    woff = woff_from(ttf)

    expect(described_class.family(woff)).to eq("Bebas Neue")
  end

  it "answers nil for what it can't read", :aggregate_failures do
    expect(described_class.family(Rails.root.join("spec/fixtures/files/brand_font.woff2").binread)).to be_nil
    expect(described_class.family("not a font")).to be_nil
    expect(described_class.metrics("\x00\x01\x00\x00".b)).to be_nil
  end

  # A WOFF 1.0 file of the same tables, each zlib-compressed.
  def woff_from(sfnt)
    tables = described_class.sfnt_tables(sfnt)
    offset = 44 + (tables.size * 20)
    directory = +"".b
    data = +"".b
    tables.each do |tag, bytes|
      packed = Zlib::Deflate.deflate(bytes)
      packed = bytes if packed.bytesize >= bytes.bytesize
      directory << [tag, offset + data.bytesize, packed.bytesize, bytes.bytesize, 0].pack("a4NNNN")
      data << packed << ("\x00".b * ((4 - (packed.bytesize % 4)) % 4))
    end
    header = ["wOFF", 0x00010000, 44 + directory.bytesize + data.bytesize, tables.size, 0, sfnt.bytesize, 1, 0, 0, 0, 0, 0, 0]
    header.pack("a4NNnnNnnNNNNN") + directory + data
  end
end
