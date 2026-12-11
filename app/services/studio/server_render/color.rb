# frozen_string_literal: true

module Studio
  class ServerRender
    # Colours as style.ts reads them: a hex or a "palette.<key>" reference.
    module Color
      TOKEN = /\Apalette\.(primary|secondary|accent|text|background)\z/
      HEX = /\A#(?:\h{3}|\h{6}|\h{8})\z/

      module_function

      # The stored colour as a hex, or nil when there is none.
      def resolve(value, palette)
        return nil if value.blank?
        return palette[Regexp.last_match(1)] if (value = value.to_s).match(TOKEN)

        value.match?(HEX) ? value : nil
      end

      # [r, g, b, alpha 0..1] of a hex colour.
      def rgba(hex)
        digits = hex.delete("#")
        digits = digits.chars.map { |c| c * 2 }.join if digits.size == 3
        r, g, b = digits[0, 6].scan(/../).map { |pair| pair.to_i(16) }
        alpha = digits.size == 8 ? digits[6, 2].to_i(16) / 255.0 : 1.0
        [r, g, b, alpha]
      end

      # "#RRGGBB" for three channel values.
      def to_hex(*channels)
        "##{channels.map { |c| c.to_i.to_s(16).rjust(2, "0") }.join.upcase}"
      end
    end
  end
end
