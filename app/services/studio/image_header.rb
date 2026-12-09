# frozen_string_literal: true

module Studio
  # The type, width and height of a PNG or JPEG, read from its first bytes, so a
  # Studio render is known without decoding it.
  module ImageHeader
    PNG_SIGNATURE = "\x89PNG\r\n\x1A\n".b
    JPEG_START = "\xFF\xD8".b

    # Start-of-frame markers, which carry the size: every SOFn except DHT (C4),
    # JPG (C8) and DAC (CC), which share the range.
    JPEG_FRAMES = ((0xC0..0xCF).to_a - [0xC4, 0xC8, 0xCC]).freeze
    # Markers with no length after them.
    JPEG_STANDALONE = [0x01, *(0xD0..0xD7)].freeze
    # How far into a JPEG to look for its size. Canvas JPEGs have it in the
    # first few hundred bytes; a camera's EXIF block can push it to ~64 KB.
    JPEG_SCAN_BYTES = 256.kilobytes

    Header = Struct.new(:content_type, :width, :height, keyword_init: true) do
      def extension
        content_type == "image/jpeg" ? "jpg" : "png"
      end
    end

    # The Header of +file+ (an IO or an uploaded file), or nil when it is not a
    # PNG or JPEG whose size can be read. The file is left rewound.
    def self.read(file)
      io = file.respond_to?(:tempfile) ? file.tempfile : file
      io.rewind
      head = io.read(JPEG_SCAN_BYTES).to_s.b
      io.rewind
      png(head) || jpeg(head)
    end

    def self.png(bytes)
      return nil unless bytes.start_with?(PNG_SIGNATURE) && bytes[12, 4] == "IHDR"

      width, height = bytes[16, 8].unpack("NN")
      sized("image/png", width, height)
    end

    # Walks the segments after SOI to the first start-of-frame.
    def self.jpeg(bytes)
      return nil unless bytes.start_with?(JPEG_START)

      at = 2
      while at + 4 <= bytes.bytesize
        return nil unless bytes.getbyte(at) == 0xFF

        marker = bytes.getbyte(at + 1)
        if marker == 0xFF # fill byte
          at += 1
          next
        end
        if JPEG_STANDALONE.include?(marker)
          at += 2
          next
        end
        return nil if [0xD9, 0xDA].include?(marker) # end of image, or the picture data, before any frame

        length = bytes[at + 2, 2].unpack1("n")
        return nil if length.nil? || length < 2

        if JPEG_FRAMES.include?(marker)
          frame = bytes[at + 5, 4]
          return nil unless frame&.bytesize == 4

          height, width = frame.unpack("nn")
          return sized("image/jpeg", width, height)
        end
        at += 2 + length
      end
      nil
    end

    def self.sized(content_type, width, height)
      return nil unless width.to_i.positive? && height.to_i.positive?

      Header.new(content_type: content_type, width: width, height: height)
    end
  end
end
