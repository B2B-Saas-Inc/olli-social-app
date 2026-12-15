# frozen_string_literal: true

module Studio
  class ServerRender
    # drawTemplate in src/lib/studio/draw.ts: one size of a template, layer by
    # layer, on an RGBA canvas. Every layer is made as a picture of its own,
    # then given its opacity and rotation about the layer's centre, and laid on.
    class Painter
      def initialize(definition:, values:, theme:, pictures:)
        @definition = definition
        @canvas_spec = definition["canvas"]
        @values = values
        @theme = theme
        @pictures = pictures
      end

      def call
        canvas = background
        @definition["layers"].each do |layer|
          next if Fill.layer_hidden?(layer, @values)

          canvas = lay(canvas, layer)
        end
        canvas
      end

      private

      def width = @canvas_spec["width"]
      def height = @canvas_spec["height"]
      def palette = @theme[:palette]

      def background
        spec = @canvas_spec["background"]
        colors = spec["type"] == "gradient" ? Array(spec["colors"]).filter_map { |c| Color.resolve(c, palette) } : []
        return Gradient.new(colors, spec["angle"].to_f, width, height).call if colors.size >= 2

        solid = Color.resolve(spec["color"], palette) || palette["background"]
        ServerRender.solid(width, height, solid)
      end

      def lay(canvas, layer)
        case layer["type"]
        when "shape" then ShapeImage.new(layer, palette).parts.reduce(canvas) { |c, part| put(c, part, layer) }
        when "image" then image_parts(layer).reduce(canvas) { |c, part| put(c, part, layer) }
        else text_parts(layer).reduce(canvas) { |c, part| put(c, part, layer) }
        end
      end

      def text_parts(layer)
        TextPainter.new(layer, box: content_box(layer), theme: @theme, values: @values).parts
      end

      def image_parts(layer)
        box = content_box(layer)
        picture = @pictures[Fill.image_key(layer, @values, @theme)]
        return [] unless picture && box[:width] >= 1 && box[:height] >= 1

        [ImageFit.new(picture, layer, box).part]
      end

      # Where a text or image layer's content goes: its own box, trimmed to the
      # canvas's safe area unless the layer opts out.
      def content_box(layer)
        own = { x: layer["x"], y: layer["y"], width: layer["width"], height: layer["height"] }
        safe = @canvas_spec["safe_area"]
        return own if safe.nil? || layer["ignore_safe_area"] || layer["type"] == "shape"

        left = [own[:x], safe["left"]].max
        top = [own[:y], safe["top"]].max
        right = [own[:x] + own[:width], width - safe["right"]].min
        bottom = [own[:y] + own[:height], height - safe["bottom"]].min
        { x: left, y: top, width: [0, right - left].max, height: [0, bottom - top].max }
      end

      # Lays a part on the canvas with the layer's opacity and rotation.
      def put(canvas, part, layer)
        image = part.image
        image = image.extract_band(0, n: 3).bandjoin(image[3].linear(layer["opacity"].to_f, 0, uchar: true)) if layer["opacity"].to_f < 1
        left = part.left
        top = part.top
        rotation = layer["rotation"].to_f
        image, left, top = rotate(image, left, top, layer, rotation) unless rotation.zero?
        canvas.composite2(image, :over, x: left.round, y: top.round)
      end

      # About the layer's centre, which is not always the part's own.
      def rotate(image, left, top, layer, degrees)
        theta = degrees * Math::PI / 180
        centre_x = layer["x"] + (layer["width"] / 2.0)
        centre_y = layer["y"] + (layer["height"] / 2.0)
        dx = left + (image.width / 2.0) - centre_x
        dy = top + (image.height / 2.0) - centre_y
        new_x = centre_x + (dx * Math.cos(theta)) - (dy * Math.sin(theta))
        new_y = centre_y + (dx * Math.sin(theta)) + (dy * Math.cos(theta))
        turned = image.premultiply.similarity(angle: -degrees, background: [0, 0, 0, 0], interpolate: Vips::Interpolate.new("bilinear")).unpremultiply
        [turned.cast(:uchar), new_x - (turned.width / 2.0), new_y - (turned.height / 2.0)]
      end
    end
  end
end
