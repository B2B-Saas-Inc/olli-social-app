# frozen_string_literal: true

module Studio
  class ServerRender
    # src/lib/studio/feed.ts and fill.ts: the values a template is filled with
    # from an RSS item (or plain fields shaped like one): each bound text field
    # takes its {{tokens}}, an image field takes the item's picture, and a
    # field the item has nothing for shows the template's own content or hides.
    class FeedFill
      TOKEN = /\{\{\s*([a-z_]+)\s*\}\}/i
      KNOWN = TemplateSchema::FEED_TOKENS.to_set
      DEFAULT_CAPTION_BIND = "{{title}}"
      SEPARATOR = /\A[^\p{L}\p{N}]*\z/
      ELLIPSIS = "…"

      # +item+ is a hash with title, description, link, author, published_at,
      # feed_name, and image: the value an image field takes, or nil.
      def initialize(definition, item)
        @definition = definition
        @item = item
      end

      def call
        values = initial_values
        Array(@definition["fields"]).each do |field|
          binding = binding_for(field)
          next unless binding

          value = field_value(field, binding)
          value = fallback(field, binding) if value.nil?
          value.nil? ? values.delete(field["key"]) : values[field["key"]] = value
        end
        values
      end

      # The template's own words and pictures, as the form starts out.
      def initial_values
        Array(@definition["fields"]).each_with_object({}) do |field, values|
          value = sample(field, first_layer(field))
          values[field["key"]] = value unless value.nil?
        end
      end

      private

      def field_value(field, binding)
        return @item[:image] if field["kind"] == "image"

        filled = fill_tokens(binding[:bind])
        return nil unless filled[:filled].positive? && filled[:text].present?

        clip(filled[:text], field["max_chars"])
      end

      def fallback(field, binding)
        binding[:if_empty] == "hide" ? { "hidden" => true } : sample(field, binding[:layer])
      end

      def first_layer(field)
        Array(@definition["layers"]).find { |layer| layer["type"] != "shape" && layer["field"] == field["key"] }
      end

      def sample(field, layer)
        return @definition.dig("caption", "text").to_s if field["key"] == "caption" && @definition["caption"]
        return layer["text"] if layer && layer["type"] == "text"

        { "asset_id" => layer["asset_id"] } if layer && layer["type"] == "image" && layer["asset_id"]
      end

      def binding_for(field)
        if field["key"] == "caption" && @definition["caption"]
          return { bind: @definition["caption"]["bind"].presence || DEFAULT_CAPTION_BIND, if_empty: "sample", layer: nil }
        end

        layer = Array(@definition["layers"]).find { |l| bound_to?(l, field) }
        layer && { bind: layer["bind"], if_empty: layer["if_empty"] || "sample", layer: layer }
      end

      def bound_to?(layer, field)
        return false if layer["type"] == "shape" || layer["field"] != field["key"] || layer["bind"].blank?

        layer["type"] == "image" ? tokens_in(layer["bind"]).include?("image") : tokens_in(layer["bind"]).any?
      end

      def tokens_in(bind)
        bind.to_s.scan(TOKEN).flatten.map(&:downcase)
      end

      def token_text(name)
        case name
        when "title" then clean(@item[:title])
        when "description" then clean(@item[:description])
        when "link" then clean(@item[:link])
        when "author" then clean(@item[:author])
        when "published_at" then @item[:published_at]&.utc&.strftime("%b %-d, %Y").to_s
        when "feed_name" then clean(@item[:feed_name])
        else ""
        end
      end

      # Replaces every {{token}}. An empty token is left out with what joins it
      # to the rest: a label in words before it, and one separator.
      def fill_tokens(bind)
        parts = split_parts(bind)
        filled = 0
        parts.each_with_index do |part, i|
          next unless part[:kind] == :token

          if part[:value].present?
            filled += 1
          else
            drop_around(parts, i, filled)
          end
        end
        text = parts.map { |part| part[:kind] == :token ? part[:value] : part[:text] }.join
        { text: text.gsub(/\s+/, " ").strip, filled: filled }
      end

      def split_parts(bind)
        parts = []
        last = 0
        bind.scan(TOKEN) do
          match = Regexp.last_match
          name = match[1].downcase
          parts << { kind: :text, text: bind[last...match.begin(0)] }
          parts << { kind: :token, value: KNOWN.include?(name) ? token_text(name) : "" }
          last = match.end(0)
        end
        parts << { kind: :text, text: bind[last..] }
      end

      def drop_around(parts, index, filled)
        before = parts[index - 1]
        after = parts[index + 1]
        before[:text] = "" if !SEPARATOR.match?(before[:text]) || filled.positive?
        after[:text] = "" if filled.zero? && index + 2 < parts.size && SEPARATOR.match?(after[:text])
      end

      # Cut to +max+ characters at a word break when one is near, with an ellipsis.
      def clip(text, max)
        chars = text.chars
        return text if max.nil? || chars.size <= max
        return ELLIPSIS[0, max] if max <= 1

        head = chars.first(max - 1).join
        space = head.rindex(" ")
        cut = space && space >= head.length * 0.6 ? head[0, space] : head
        cut.sub(/[\s.,;:!?\-–—]+\z/, "") + ELLIPSIS
      end

      def clean(value)
        value.to_s.gsub(/\s+/, " ").strip
      end
    end
  end
end
