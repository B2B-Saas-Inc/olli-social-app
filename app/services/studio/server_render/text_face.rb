# frozen_string_literal: true

module Studio
  class ServerRender
    # One font setting (family, weight, italic): measures and draws a line of
    # text with Pango through libvips. libvips returns only the inked part of a
    # line, with its offset inside Pango's own box, so widths are read as the
    # right edge of the line followed by an "H", less that of an "H" alone, and
    # the baseline is where an "H" ends.
    class TextFace
      Line = Struct.new(:mask, :left, :top, keyword_init: true)

      def initialize(family:, weight:, italic:)
        @family = Fonts.family(family)
        @weight = weight
        @italic = italic
        @widths = {}
        @marks = {}
        Fonts.register!
      end

      # The advance width of +text+ at +size+, without letter spacing.
      def width(text, size)
        @widths[[text, size]] ||= begin
          image = glyphs("#{text}H", size)
          image ? (image.xoffset + image.width) - mark(size)[:right] : 0.0
        end
      end

      # The ascent and descent of the font, in pixels at +size+: what a browser
      # centres "middle" text on.
      def middle_offset(size)
        ascent, descent = Fonts.metrics(@family)
        (ascent - descent) / 2 * size
      end

      # The inked mask of +text+, positioned from the line's origin on its
      # baseline: +left+ is the offset from the origin, +top+ the offset from
      # the baseline (negative above it). Nil for text with no ink.
      def line(text, size, spacing)
        image = glyphs(text, size, spacing)
        return nil unless image

        Line.new(mask: image, left: image.xoffset, top: image.yoffset - mark(size)[:baseline])
      end

      private

      def mark(size)
        @marks[size] ||= begin
          image = glyphs("H", size)
          { right: image.xoffset + image.width, baseline: image.yoffset + image.height }
        end
      end

      def glyphs(text, size, spacing = 0)
        return nil if text.strip.empty?

        Vips::Image.text(markup(text, size, spacing), dpi: 72)
      rescue Vips::Error
        nil
      end

      def markup(text, size, spacing)
        attributes = {
          font_family: @family, font_weight: @weight, font_style: @italic ? "italic" : "normal",
          font_size: (size * 1024).round, letter_spacing: (spacing * 1024).round
        }.map { |key, value| %(#{key}="#{value}") }.join(" ")
        "<span #{attributes}>#{ERB::Util.html_escape(text)}</span>"
      end
    end
  end
end
