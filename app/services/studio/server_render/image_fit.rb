# frozen_string_literal: true

module Studio
  class ServerRender
    # drawImageLayer and fitImage in src/lib/studio/draw.ts: a picture cropped
    # (cover) or placed (contain) in the layer's box around its focal point,
    # with the box's rounded corners.
    class ImageFit
      def initialize(picture, layer, box)
        @picture = picture
        @box = box
        @fit = layer["fit"]
        @radius = layer["radius"].to_f
        focus = layer["focus"] || {}
        @fx = clamp(focus["x"])
        @fy = clamp(focus["y"])
      end

      def part
        width = @box[:width].round
        height = @box[:height].round
        tile = rounded(placed(width, height), width, height)
        TextPainter::Part.new(image: tile, left: @box[:x], top: @box[:y])
      end

      private

      def placed(width, height)
        @fit == "contain" ? contain(width, height) : cover(width, height)
      end

      # The part of the picture that fills the box, centred on the focal point.
      def cover(width, height)
        scale = [width.to_f / @picture.width, height.to_f / @picture.height].max
        crop_w = [width / scale, @picture.width].min
        crop_h = [height / scale, @picture.height].min
        left = ((@picture.width * @fx) - (crop_w / 2)).clamp(0, @picture.width - crop_w)
        top = ((@picture.height * @fy) - (crop_h / 2)).clamp(0, @picture.height - crop_h)
        piece = @picture.crop(left.round, top.round, [crop_w.round, 1].max.clamp(1, @picture.width - left.round),
                              [crop_h.round, 1].max.clamp(1, @picture.height - top.round))
        resized(piece, width, height)
      end

      # The whole picture, as large as fits, placed by the focal point.
      def contain(width, height)
        scale = [width.to_f / @picture.width, height.to_f / @picture.height].min
        shown_w = [(@picture.width * scale).round, 1].max
        shown_h = [(@picture.height * scale).round, 1].max
        blank = ServerRender.solid(width, height, "#00000000")
        blank.composite2(resized(@picture, shown_w, shown_h), :over, x: ((width - shown_w) * @fx).round, y: ((height - shown_h) * @fy).round)
      end

      def resized(image, width, height)
        return image if image.width == width && image.height == height

        image.premultiply.resize(width.to_f / image.width, vscale: height.to_f / image.height, kernel: :lanczos3).unpremultiply.cast(:uchar)
      end

      def rounded(image, width, height)
        radius = [@radius, width / 2.0, height / 2.0].min
        return image unless radius.positive?

        mask = Coverage.of(:rect, tile: [width, height], box: [0, 0, width, height], radius: radius)
        image.extract_band(0, n: 3).bandjoin((image[3] * mask).cast(:uchar))
      end

      def clamp(value)
        number = Float(value, exception: false)
        number&.finite? ? number.clamp(0.0, 1.0) : 0.5
      end
    end
  end
end
