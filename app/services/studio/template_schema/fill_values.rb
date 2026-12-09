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

          if field["kind"] == "image"
            asset_id = value.is_a?(Hash) ? value["asset_id"].to_s : ""
            values[field["key"]] = { "asset_id" => asset_id } if asset_id.match?(UUID)
          elsif value.is_a?(String)
            values[field["key"]] = value.slice(0, field["max_chars"] || MAX_TEXT)
          end
        end
      end

      # Image asset ids a definition or a set of values points at.
      def asset_ids(definition, values = {})
        from_layers = Array(definition["layers"]).filter_map { |layer| layer["asset_id"] }
        from_values = values.values.grep(Hash).filter_map { |value| value["asset_id"] }
        (from_layers + from_values).uniq
      end
    end
  end
end
