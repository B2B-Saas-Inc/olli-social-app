# frozen_string_literal: true

module Studio
  module TemplateSchema
    # How single values are coerced: numbers, colours, fonts, keys.
    module Values
      def field_key(raw)
        key = raw.to_s.downcase.gsub(/[^a-z0-9_]+/, "_").gsub(/\A_+|_+\z/, "").slice(0, 40)
        key.presence
      end

      def font(raw)
        FONTS.find { |f| f.casecmp?(raw.to_s.strip) } || DEFAULT_FONT
      end

      # "heading", "body", or one of FONTS by name.
      def font_ref(raw)
        value = raw.to_s.strip
        return value.downcase if %w[heading body].include?(value.downcase)

        FONTS.find { |f| f.casecmp?(value) } || "body"
      end

      def color(raw, default)
        value = raw.to_s.strip
        return value if value.match?(TOKEN)

        hex(value) || default
      end

      def hex(raw)
        value = raw.to_s.strip
        return nil unless value.match?(HEX)

        value = "##{value[1] * 2}#{value[2] * 2}#{value[3] * 2}" if value.length == 4
        value.upcase
      end

      def pick(raw, allowed)
        allowed.include?(raw) ? raw : allowed.first
      end

      def num(raw, default, min, max)
        value = Float(raw, exception: false)
        value = default if value.nil? || !value.finite?
        value.clamp(min, max).round(2).then { |v| (v % 1).zero? ? v.to_i : v }
      end

      def int(raw, default, min, max)
        num(raw, default, min, max).round
      end

      # Text with at least one {{token}}, or nil. Unknown tokens are kept: the
      # fill-in treats them as empty, so the template's own words show.
      def text_bind(raw)
        value = raw.to_s.slice(0, MAX_BIND)
        value.match?(TOKEN_PATTERN) ? value : nil
      end

      # An image layer can only take the item's picture.
      def image_bind(raw)
        raw.to_s.scan(TOKEN_PATTERN).flatten.map(&:downcase).include?("image") ? "{{image}}" : nil
      end

      def deep_stringify(value)
        case value
        when Hash then value.to_h { |k, v| [k.to_s, deep_stringify(v)] }
        when Array then value.map { |v| deep_stringify(v) }
        when ActionController::Parameters then deep_stringify(value.to_unsafe_h)
        else value
        end
      end

      def unique_id(raw, type, ids)
        base = raw.to_s.downcase.gsub(/[^a-z0-9_-]+/, "-").gsub(/\A-+|-+\z/, "").slice(0, 32)
        base = type unless base.match?(ID)
        id = base
        n = 1
        id = "#{base}-#{n += 1}" while ids.include?(id)
        ids << id
        id
      end

      # "caption" names the post copy, which is not drawn on the canvas.
      def layer_field_key(raw)
        key = field_key(raw)
        key == "caption" ? "caption_text" : key
      end
    end
  end
end
