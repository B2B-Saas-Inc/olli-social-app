# frozen_string_literal: true

module Figma
  # A Figma text node's TypeStyle as a Studio text style. Sizes are multiplied
  # by +scale+, the factor the frame is brought into Studio at.
  class TextStyle
    ALIGN = { "LEFT" => "left", "CENTER" => "center", "RIGHT" => "right", "JUSTIFIED" => "left" }.freeze
    VERTICAL = { "TOP" => "top", "CENTER" => "middle", "BOTTOM" => "bottom" }.freeze
    CASES = { "UPPER" => "uppercase", "LOWER" => "lowercase" }.freeze
    # From this size up, a font Studio does not have is set in the heading font.
    HEADING_FROM = 40

    def initialize(node, scale)
      @node = node
      @style = node["style"].is_a?(Hash) ? node["style"] : {}
      @scale = scale
    end

    def to_h
      {
        "font" => font, "size" => size.round(1), "min_size" => (size * 0.6).round(1),
        "weight" => (@style["fontWeight"] || 400).to_i, "italic" => @style["italic"] == true,
        "color" => color, "align" => ALIGN.fetch(@style["textAlignHorizontal"], "left"),
        "vertical_align" => VERTICAL.fetch(@style["textAlignVertical"], "top"),
        "line_height" => line_height.round(2), "letter_spacing" => (@style["letterSpacing"].to_f * @scale).round(1),
        "transform" => CASES.fetch(@style["textCase"], "none"), "max_lines" => max_lines
      }
    end

    def align = ALIGN.fetch(@style["textAlignHorizontal"], "left")

    private

    def size
      (@style["fontSize"] || 16).to_f * @scale
    end

    # One of Studio's fonts by name, else the template's heading or body font.
    def font
      family = @style["fontFamily"].to_s
      Studio::TemplateSchema::FONTS.find { |name| name.casecmp?(family) } || (size >= HEADING_FROM ? "heading" : "body")
    end

    def color
      paint = Paints.visible(@node["fills"]).last
      Paints.flat(paint) || "#111111"
    end

    # Figma's line height in pixels over the font size; Studio's default when
    # the font's own spacing is in use.
    def line_height
      pixels = @style["lineHeightPx"].to_f
      font_size = (@style["fontSize"] || 16).to_f
      return 1.2 if @style["lineHeightUnit"] == "INTRINSIC_%" || pixels <= 0 || font_size <= 0

      (pixels / font_size).clamp(0.7, 3.0)
    end

    # The lines Figma shows: its own limit when it cuts text off, else as many
    # as the box holds.
    def max_lines
      return @style["maxLines"].to_i.clamp(1, 20) if @style["textTruncation"] == "ENDING" && @style["maxLines"].to_i.positive?

      line = line_height * (@style["fontSize"] || 16).to_f
      height = @node.dig("absoluteBoundingBox", "height").to_f
      line.positive? ? (height / line).round.clamp(1, 20) : 0
    end
  end
end
