# frozen_string_literal: true

module Figma
  # Reads Figma paints (a node's fills and strokes) as Studio colours.
  module Paints
    module_function

    # The paints that show, bottom to top.
    def visible(paints)
      Array(paints).grep(Hash).select { |paint| paint["visible"] != false && (paint["opacity"] || 1).to_f > 0.01 }
    end

    # "#RRGGBB", or "#RRGGBBAA" when it is see-through. Figma gives each
    # channel as 0 to 1, and a paint's own opacity apart from its colour's.
    def hex(color, opacity = 1)
      return nil unless color.is_a?(Hash)

      red, green, blue = %w[r g b].map { |key| (color[key].to_f.clamp(0, 1) * 255).round }
      alpha = (color["a"] || 1).to_f * opacity.to_f
      channels = [red, green, blue]
      channels << (alpha.clamp(0, 1) * 255).round if alpha < 0.995
      "##{channels.map { |channel| channel.to_s(16).rjust(2, "0") }.join.upcase}"
    end

    # One colour for a paint: its own when solid, the middle of a gradient.
    def flat(paint)
      case paint&.dig("type")
      when "SOLID" then hex(paint["color"], paint["opacity"] || 1)
      when /\AGRADIENT_/
        stops = Array(paint["gradientStops"]).grep(Hash)
        hex(stops[stops.size / 2]&.dig("color"), paint["opacity"] || 1)
      end
    end

    # A canvas background for a linear gradient, or nil. Studio's angle is the
    # CSS one: 0 points up and 90 to the right.
    def gradient(paint, width, height)
      return nil unless paint&.dig("type") == "GRADIENT_LINEAR"

      colors = Array(paint["gradientStops"]).grep(Hash).filter_map { |stop| hex(stop["color"])&.slice(0, 7) }
      from, to = Array(paint["gradientHandlePositions"]).first(2)
      return nil unless colors.size >= 2 && from.is_a?(Hash) && to.is_a?(Hash)

      dx = (to["x"].to_f - from["x"].to_f) * width
      dy = (to["y"].to_f - from["y"].to_f) * height
      angle = (Math.atan2(dx, -dy) * 180 / Math::PI).round % 360
      { "type" => "gradient", "colors" => [colors.first, colors[colors.size / 2], colors.last].uniq.first(3), "angle" => angle }
    end
  end
end
