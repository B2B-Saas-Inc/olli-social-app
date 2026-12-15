# frozen_string_literal: true

module Studio
  class ServerRender
    # drawText in src/lib/studio/draw.ts: the highlight behind a text layer and
    # its lines, as pictures with the places they go. Lines are drawn one by one
    # where the canvas would put them: wrapped and shrunk by TextLayout, each at
    # the middle of its line box.
    class TextPainter
      Part = Struct.new(:image, :left, :top, keyword_init: true)

      def initialize(layer, box:, theme:, values:)
        @layer = layer
        @style = layer["style"]
        @box = box
        @palette = theme[:palette]
        @font_family = font_family(theme[:fonts])
        @font_family = theme[:font_names].fetch(@font_family, @font_family) if theme[:font_names]
        @text = Fill.apply_transform(Fill.text_for(layer, values), @style["transform"])
      end

      # The parts to lay down, in order, for a layer that is not hidden.
      def parts
        [highlight, *lines].compact
      end

      private

      def highlight
        color = Color.resolve(@style["background"], @palette)
        return nil unless color

        Part.new(image: ServerRender.solid(@layer["width"].round, @layer["height"].round, color),
                 left: @layer["x"], top: @layer["y"])
      end

      def lines
        return [] if @text.strip.empty? || @box[:width] <= 0 || @box[:height] <= 0

        face = TextFace.new(family: @font_family, weight: @style["weight"].to_i, italic: @style["italic"] == true)
        layout = TextLayout.new(text: @text, style: @style, width: @box[:width], height: @box[:height]) { |t, size| face.width(t, size) }.call
        top = first_line_top(layout)
        layout.lines.each_with_index.filter_map do |line, i|
          draw_line(face, layout, line, top + (layout.line_height * (i + 0.5)))
        end
      end

      def first_line_top(layout)
        total = layout.lines.size * layout.line_height
        case @style["vertical_align"]
        when "top" then @box[:y]
        when "bottom" then @box[:y] + @box[:height] - total
        else @box[:y] + ((@box[:height] - total) / 2)
        end
      end

      def draw_line(face, layout, line, center)
        ink = face.line(line, layout.font_size, layout.letter_spacing)
        return nil unless ink

        color = Color.resolve(@style["color"], @palette) || @palette["text"]
        baseline = center + face.middle_offset(layout.font_size)
        origin = line_origin(face.width(line, layout.font_size) + (layout.letter_spacing * [0, line.each_char.count - 1].max))
        Part.new(image: tint(ink.mask, color), left: origin + ink.left, top: baseline + ink.top)
      end

      def line_origin(width)
        case @style["align"]
        when "right" then @box[:x] + @box[:width] - width
        when "center" then @box[:x] + ((@box[:width] - width) / 2)
        else @box[:x]
        end
      end

      def tint(mask, color)
        r, g, b, alpha = Color.rgba(color)
        ServerRender.solid(mask.width, mask.height, Color.to_hex(r, g, b))
                    .extract_band(0, n: 3).bandjoin(mask.linear(alpha, 0, uchar: true))
      end

      def font_family(fonts)
        case @style["font"]
        when "heading" then fonts["heading"]
        when "body" then fonts["body"]
        else TemplateSchema::FONTS.include?(@style["font"]) ? @style["font"] : fonts["body"]
        end
      end
    end
  end
end
