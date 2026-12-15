# frozen_string_literal: true

# rubocop:disable Style/NumericPredicate -- comparisons here are libvips operations on whole images

module Studio
  class ServerRender
    # Anti-aliased shapes, drawn with plain libvips arithmetic: the signed
    # distance from each pixel's centre to the shape's edge (negative inside),
    # turned into coverage over one pixel. Nothing is decoded, so it needs no
    # SVG loader.
    module Coverage
      module_function

      # A 0..1 float picture of +tile_width+ x +tile_height+ pixels, 1 inside the
      # +kind+ (:rect or :ellipse) whose box starts at (left, top).
      def of(kind, tile:, box:, radius: 0)
        distance = distance(kind, tile, box, radius)
        clamp01(distance.linear(-1, 0.5))
      end

      # 1 where the edge, drawn +thickness+ wide and centred on it, covers the pixel.
      def edge(kind, tile:, box:, radius:, thickness:)
        distance = distance(kind, tile, box, radius).abs
        clamp01(distance.linear(-1, (thickness / 2.0) + 0.5))
      end

      def distance(kind, tile, box, radius)
        left, top, width, height = box
        xy = Vips::Image.xyz(*tile).cast(:float)
        x = xy[0] + (0.5 - left - (width / 2.0))
        y = xy[1] + (0.5 - top - (height / 2.0))
        kind == :ellipse ? ellipse(x, y, width, height) : rectangle(x, y, width, height, radius)
      end

      def ellipse(across, down, width, height)
        rx = width / 2.0
        ry = height / 2.0
        ((((across / rx)**2) + ((down / ry)**2))**0.5).linear(1, -1) * [rx, ry].min
      end

      # The distance to a box with rounded corners.
      def rectangle(across, down, width, height, radius)
        r = [radius, width / 2.0, height / 2.0].min
        qx = across.abs.linear(1, -((width / 2.0) - r))
        qy = down.abs.linear(1, -((height / 2.0) - r))
        outside = ((positive(qx)**2) + (positive(qy)**2))**0.5
        inside = (qx > qy).ifthenelse(qx, qy).then { |m| (m > 0).ifthenelse(0, m) }
        outside + inside - r
      end

      def positive(image)
        (image > 0).ifthenelse(image, 0)
      end

      def clamp01(image)
        (image > 1).ifthenelse(1, (image < 0).ifthenelse(0, image))
      end

      # A colour laid through +alpha+ (a 0..1 float picture), with the colour's own alpha.
      def paint(alpha, hex)
        r, g, b, own = Color.rgba(hex)
        base = alpha.new_from_image([r, g, b]).cast(:uchar)
        base.bandjoin((alpha * (255 * own)).cast(:uchar)).copy(interpretation: :srgb)
      end
    end
  end
end
# rubocop:enable Style/NumericPredicate
