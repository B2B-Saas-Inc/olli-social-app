# frozen_string_literal: true

require "zlib"

# Plain PNGs and JPEGs of a given size, for checks that read an image's
# dimensions.
module PngHelpers
  def blank_png(width, height)
    row = "\x00".b + ("\xFF\xFF\xFF".b * width)
    chunk = lambda do |type, data|
      [data.bytesize].pack("N") + type + data + [Zlib.crc32(type + data)].pack("N")
    end
    bytes = "\x89PNG\r\n\x1A\n".b +
            chunk.call("IHDR", [width, height, 8, 2, 0, 0, 0].pack("NNCCCCC")) +
            chunk.call("IDAT", Zlib::Deflate.deflate(row * height)) +
            chunk.call("IEND", "")
    file = Tempfile.new(["blank-#{width}x#{height}", ".png"], binmode: true)
    file.write(bytes)
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "image/png", true)
  end

  # The segments of a JPEG as a canvas writes them (SOI, JFIF, a quantisation
  # table, the frame with its size), then the end marker. Only what precedes
  # the picture data is read, so the scan is left out.
  # +frame+ picks the start-of-frame marker: 0xC0 baseline, 0xC2 progressive.
  def jpeg_bytes(width, height, frame: 0xC0, before_frame: "".b)
    segment = ->(marker, data) { [0xFF, marker].pack("CC") + [data.bytesize + 2].pack("n") + data }
    "\xFF\xD8".b +
      segment.call(0xE0, "JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00".b) +
      before_frame +
      segment.call(0xDB, "\x00".b + ("\x01".b * 64)) +
      segment.call(frame, [8, height, width, 3, 1, 0x11, 0, 2, 0x11, 0, 3, 0x11, 0].pack("CnnCCCCCCCCCC")) +
      "\xFF\xD9".b
  end

  def blank_jpeg(width, height, **)
    file = Tempfile.new(["blank-#{width}x#{height}", ".jpg"], binmode: true)
    file.write(jpeg_bytes(width, height, **))
    file.rewind
    Rack::Test::UploadedFile.new(file.path, "image/jpeg", true)
  end
end

RSpec.configure { |config| config.include PngHelpers }
