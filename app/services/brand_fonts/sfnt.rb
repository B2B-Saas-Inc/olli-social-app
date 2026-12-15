# frozen_string_literal: true

require "zlib"

module BrandFonts
  # Reads the few things Olli needs from a font file: the family name stored
  # inside it, which is the name Pango knows it by when the server draws an
  # image, and its ascent and descent. TrueType, OpenType and WOFF are read;
  # WOFF2 is Brotli-compressed, which Ruby can't unpack, so it answers nil.
  module Sfnt
    # nameID 16 is the typographic family ("Acme Sans" for Acme Sans Bold);
    # nameID 1 is the legacy family, which some fonts use alone.
    FAMILY_IDS = [16, 1].freeze

    module_function

    # The family name inside the font, or nil when it can't be read.
    def family(bytes)
      name = tables(bytes)["name"]
      name && read_family(name)
    rescue StandardError
      nil
    end

    # [ascent, descent] in em from the hhea table, or nil.
    def metrics(bytes)
      found = tables(bytes)
      head = found["head"]
      hhea = found["hhea"]
      return nil unless head && hhea

      units = head.byteslice(18, 2).unpack1("n").to_f
      ascent, descent = hhea.byteslice(4, 4).unpack("s>s>")
      [ascent / units, -descent / units]
    rescue StandardError
      nil
    end

    # The tables of a TrueType, OpenType or WOFF file, by tag.
    def tables(bytes)
      bytes = bytes.b
      case bytes.byteslice(0, 4)
      when "wOFF" then woff_tables(bytes)
      when "\x00\x01\x00\x00".b, "OTTO", "true" then sfnt_tables(bytes)
      else {}
      end
    end

    def sfnt_tables(bytes)
      count = bytes.byteslice(4, 2).unpack1("n")
      (0...count).to_h do |i|
        tag, _sum, offset, length = bytes.byteslice(12 + (i * 16), 16).unpack("a4NNN")
        [tag, bytes.byteslice(offset, length)]
      end
    end

    def woff_tables(bytes)
      count = bytes.byteslice(12, 2).unpack1("n")
      (0...count).to_h do |i|
        tag, offset, compressed, original = bytes.byteslice(44 + (i * 20), 20).unpack("a4NNN")
        data = bytes.byteslice(offset, compressed)
        [tag, compressed < original ? Zlib::Inflate.inflate(data) : data]
      end
    end

    def read_family(table)
      count, strings = table.byteslice(2, 4).unpack("nn")
      records = (0...count).map { |i| table.byteslice(6 + (i * 12), 12).unpack("n6") }
      FAMILY_IDS.each do |name_id|
        found = records.select { |record| record[3] == name_id }
        record = found.find { |r| r[0] == 3 && r[2] == 0x409 } || found.find { |r| r[0] == 3 } || found.first
        next unless record

        raw = table.byteslice(strings + record[5], record[4])
        text = record[0] == 1 ? raw.force_encoding(Encoding::MACROMAN) : raw.force_encoding(Encoding::UTF_16BE)
        value = text.encode(Encoding::UTF_8, invalid: :replace, undef: :replace).strip
        return value if value.present?
      end
      nil
    end
  end
end
