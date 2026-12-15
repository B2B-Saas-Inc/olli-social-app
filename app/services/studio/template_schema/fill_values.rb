# frozen_string_literal: true

module Studio
  module TemplateSchema
    # The fill-in values an image was made with, and the images they point at.
    module FillValues
      # The fill-in values a render was made with, limited to the template's own
      # fields. Text is cut to the field's length; images must be asset ids.
      def normalize_values(definition, raw)
        raw = deep_stringify(raw)
        raw = {} unless raw.is_a?(Hash)

        Array(definition["fields"]).each_with_object({}) do |field, values|
          value = raw[field["key"]]
          next if value.nil?

          if value.is_a?(Hash) && value["hidden"] == true
            values[field["key"]] = { "hidden" => true }
          elsif field["kind"] == "image"
            image = image_value(value)
            values[field["key"]] = image if image
          elsif value.is_a?(String)
            values[field["key"]] = value.slice(0, field["max_chars"] || MAX_TEXT)
          end
        end
      end

      # A Library image ({ asset_id }) or an RSS item's picture ({ feed_item_id }).
      def image_value(value)
        return nil unless value.is_a?(Hash)

        %w[asset_id feed_item_id].each do |key|
          id = value[key].to_s
          return { key => id } if id.match?(UUID)
        end
        nil
      end

      # RSS item ids whose pictures a set of values shows.
      def feed_item_ids(values)
        values.values.grep(Hash).filter_map { |value| value["feed_item_id"] }.uniq
      end

      # Image asset ids a definition or a set of values points at.
      def asset_ids(definition, values = {})
        layers = Array(definition["layers"]) + Array(definition["sizes"]).flat_map { |size| Array(size["layers"]) }
        from_layers = layers.filter_map { |layer| layer["asset_id"] }
        from_values = values.values.grep(Hash).filter_map { |value| value["asset_id"] }
        (from_layers + from_values).uniq
      end
    end
  end
end
