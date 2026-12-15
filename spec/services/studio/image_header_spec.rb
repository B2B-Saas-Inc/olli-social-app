# frozen_string_literal: true

require "rails_helper"

RSpec.describe Studio::ImageHeader do
  def read(bytes)
    described_class.read(StringIO.new(bytes.b))
  end

  it "reads a PNG's type and size" do
    header = described_class.read(blank_png(1080, 1350))

    expect(header).to have_attributes(content_type: "image/png", width: 1080, height: 1350, extension: "png")
  end

  it "reads a baseline JPEG's type and size" do
    header = described_class.read(blank_jpeg(1080, 1350))

    expect(header).to have_attributes(content_type: "image/jpeg", width: 1080, height: 1350, extension: "jpg")
  end

  it "reads a progressive JPEG" do
    expect(read(jpeg_bytes(1920, 1080, frame: 0xC2))).to have_attributes(width: 1920, height: 1080)
  end

  it "walks past metadata, fill bytes and Huffman tables to the frame" do
    exif = [0xFF, 0xE1].pack("CC") + [2 + 40_000].pack("n") + ("x" * 40_000)
    huffman = [0xFF, 0xC4].pack("CC") + [2 + 3].pack("n") + "\x00\x01\x02".b
    bytes = jpeg_bytes(1080, 1920, before_frame: exif.b + "\xFF\xFF".b + huffman)

    expect(read(bytes)).to have_attributes(content_type: "image/jpeg", width: 1080, height: 1920)
  end

  it "leaves the file rewound" do
    io = StringIO.new(jpeg_bytes(1080, 1080))
    io.read(5)

    described_class.read(io)

    expect(io.pos).to eq(0)
  end

  it "returns nil for a file it cannot size" do
    expect(read("%PDF-1.4 not an image")).to be_nil
    expect(read("")).to be_nil
    expect(read(jpeg_bytes(1080, 1080)[0, 30])).to be_nil
    expect(read("\xFF\xD8\xFF\xDA\x00\x02".b)).to be_nil
    expect(read(jpeg_bytes(0, 1080))).to be_nil
  end
end
