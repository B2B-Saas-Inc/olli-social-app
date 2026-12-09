# frozen_string_literal: true

require "zlib"

# Plain PNGs of a given size, for checks that read an image's dimensions.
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
end

RSpec.configure { |config| config.include PngHelpers }
