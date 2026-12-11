# frozen_string_literal: true

module Studio
  class ServerRender
    # drawShape in src/lib/studio/draw.ts: a rectangle with rounded corners, an
    # ellipse or a line, with its fill and stroke. The stroke is centred on
    # the edge, so the picture reaches half a stroke beyond the layer's box.
    class ShapeImage
      def initialize(layer, palette)
        @layer = layer
        @palette = palette
        @width = layer["width"].to_f
        @height = layer["height"].to_f
      end

      # The pictures to lay down, in order (the fill, then the stroke).
      def parts
        fill = Color.resolve(@layer["fill"], @palette)
        stroke = @layer["stroke"] && Color.resolve(@layer["stroke"]["color"], @palette)
        thickness = @layer["stroke"] ? @layer["stroke"]["width"].to_f : nil
        return line(stroke || fill || @palette["text"], thickness || [@width, @height].min.clamp(1..)) if @layer["shape"] == "line"

        kind = @layer["shape"] == "ellipse" ? :ellipse : :rect
        reach = stroke && thickness.positive? ? thickness / 2 : 0
        tile, box, origin = frame(reach)
        radius = @layer["radius"].to_f
        [(part(Coverage.of(kind, tile: tile, box: box, radius: radius), fill, origin) if fill),
         (part(Coverage.edge(kind, tile: tile, box: box, radius: radius, thickness: thickness), stroke, origin) if reach.positive?)].compact
      end

      private

      def line(color, thickness)
        horizontal = @width >= @height
        box = horizontal ? [0, (@height - thickness) / 2, @width, thickness] : [(@width - thickness) / 2, 0, thickness, @height]
        reach = [thickness - (horizontal ? @height : @width), 0].max / 2.0
        tile, box, origin = frame(reach.ceil, box)
        [part(Coverage.of(:rect, tile: tile, box: box), color, origin)]
      end

      # The tile size, the box inside it, and the tile's origin on the canvas.
      def frame(reach, box = [0, 0, @width, @height])
        pad = reach.ceil + 1
        left = (@layer["x"] - pad).floor
        top = (@layer["y"] - pad).floor
        shift = [@layer["x"] - left, @layer["y"] - top]
        tile = [(@width + (2 * pad) + 1).ceil, (@height + (2 * pad) + 1).ceil]
        [tile, [shift[0] + box[0], shift[1] + box[1], box[2], box[3]], [left, top]]
      end

      def part(alpha, color, origin)
        TextPainter::Part.new(image: Coverage.paint(alpha, color), left: origin[0], top: origin[1])
      end
    end
  end
end
