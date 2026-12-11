# frozen_string_literal: true

module Studio
  class ServerRender
    # A CSS linear gradient over the canvas: 0 degrees points up, 90 right,
    # the line running corner to corner as gradientLine in draw.ts has it.
    class Gradient
      STEPS = 1024

      def initialize(colors, angle, width, height)
        @colors = colors.map { |color| Color.rgba(color).first(3) }
        @angle = angle
        @width = width
        @height = height
      end

      def call
        radians = @angle * Math::PI / 180
        dx = Math.sin(radians)
        dy = -Math.cos(radians)
        half = ((@width * dx).abs + (@height * dy).abs) / 2
        length = [2 * half, 1e-6].max
        # How far along the gradient line each pixel lies, 0 to 1.
        along = ((Vips::Image.xyz(@width, @height)[0] - ((@width / 2.0) - (dx * half))) * dx / length) +
                ((Vips::Image.xyz(@width, @height)[1] - ((@height / 2.0) - (dy * half))) * dy / length)
        index = (Coverage.clamp01(along) * (STEPS - 1)).cast(:ushort)
        bands = (0..2).map { |band| index.maplut(lut(band)) }
        bands.first.bandjoin(bands[1..]).bandjoin(255).cast(:uchar).copy(interpretation: :srgb)
      end

      private

      # One channel's value at each step, from the colour stops spread evenly.
      def lut(band)
        values = Array.new(STEPS) do |i|
          position = i.to_f / (STEPS - 1) * (@colors.size - 1)
          lower = [position.floor, @colors.size - 2].min
          mix = position - lower
          (@colors[lower][band] * (1 - mix)) + (@colors[lower + 1][band] * mix)
        end
        Vips::Image.new_from_array([values])
      end
    end
  end
end
