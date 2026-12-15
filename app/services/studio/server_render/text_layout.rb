# frozen_string_literal: true

module Studio
  class ServerRender
    # src/lib/studio/textLayout.ts: wrap at the design size, shrink down to
    # min_size to fit the box and max_lines, and only then cut with an ellipsis.
    # +measure+ is a block taking (text, size) and giving a width in pixels.
    class TextLayout
      Result = Struct.new(:lines, :font_size, :line_height, :letter_spacing, :truncated)

      ELLIPSIS = "…"
      SIZE_PRECISION = 0.25

      def initialize(text:, style:, width:, height:, &measure)
        @style = style
        @width = width
        @height = height
        @measure = measure
        @paragraphs = text.gsub(/\r\n?/, "\n").split("\n", -1)
        max = style["max_lines"].to_i
        @max_lines = max.positive? ? max : Float::INFINITY
        @design = style["size"].to_f
        @min_size = [style["min_size"].to_f, @design].min
      end

      def call
        fitted = attempt(@design)
        return fitted if fitted
        return largest_fit if @min_size < @design && attempt(@min_size)

        cut
      end

      private

      def attempt(size)
        spacing = spacing_at(size)
        lines = wrap(size, spacing)
        line_height = size * @style["line_height"].to_f
        return nil unless lines.size <= @max_lines && lines.size * line_height <= @height + 0.5

        Result.new(lines, size, line_height, spacing, false)
      end

      # Smaller text never needs more lines, so search for the largest size that fits.
      def largest_fit
        best = attempt(@min_size)
        low = @min_size
        high = @design
        while high - low > SIZE_PRECISION
          middle = (low + high) / 2
          if (fits = attempt(middle))
            best = fits
            low = middle
          else
            high = middle
          end
        end
        rounded = (best.font_size / SIZE_PRECISION).floor * SIZE_PRECISION
        (rounded >= @min_size && rounded != best.font_size ? attempt(rounded) : nil) || best
      end

      def cut
        size = @min_size
        spacing = spacing_at(size)
        line_height = size * @style["line_height"].to_f
        lines = wrap(size, spacing)
        room = [@max_lines, ((@height + 0.5) / line_height).floor].min.clamp(1..)
        return Result.new(lines, size, line_height, spacing, false) if lines.size <= room

        kept = lines.first(room)
        kept[room - 1] = with_ellipsis(kept[room - 1].to_s) { |t| measured(t, size, spacing) }
        Result.new(kept, size, line_height, spacing, true)
      end

      def spacing_at(size)
        spacing = @style["letter_spacing"].to_f
        @design.positive? ? spacing * (size / @design) : spacing
      end

      def measured(text, size, spacing)
        @measure.call(text, size) + (spacing * [0, text.each_char.count - 1].max)
      end

      def wrap(size, spacing)
        width_of = ->(t) { measured(t, size, spacing) }
        @paragraphs.flat_map { |paragraph| wrap_paragraph(paragraph, width_of) }
      end

      # Greedy word wrap; a word wider than the box is split between characters.
      def wrap_paragraph(paragraph, width_of)
        words = paragraph.split(/ +/).reject(&:empty?)
        return [""] if words.empty?

        lines = []
        line = ""
        words.each do |word|
          candidate = line.empty? ? word : "#{line} #{word}"
          if width_of.call(candidate) <= @width
            line = candidate
            next
          end
          lines << line unless line.empty?
          if width_of.call(word) <= @width
            line = word
            next
          end
          pieces = break_word(word, width_of)
          lines.concat(pieces[0...-1])
          line = pieces.last.to_s
        end
        lines << line
      end

      def break_word(word, width_of)
        pieces = []
        piece = +""
        word.each_char do |char|
          if !piece.empty? && width_of.call(piece + char) > @width
            pieces << piece
            piece = +char
          else
            piece << char
          end
        end
        pieces << piece
      end

      def with_ellipsis(line, &width_of)
        chars = line.rstrip.chars
        chars.pop while chars.any? && width_of.call(chars.join + ELLIPSIS) > @width
        chars.join.rstrip + ELLIPSIS
      end
    end
  end
end
