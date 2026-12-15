# frozen_string_literal: true

module Studio
  module TemplateSchema
    # A template's design at the other standard post shapes. Each has its own
    # canvas and layers; fields, palette, fonts and the post text are shared.
    # src/lib/studio/sizes.ts lays out the shapes that are not stored yet.
    module Sizes
      # The standard post shapes, key => [width, height]. The browser exports
      # each other shape at these sizes.
      SIZE_SHAPES = {
        "1:1" => [1080, 1080], "4:5" => [1080, 1350], "9:16" => [1080, 1920], "16:9" => [1920, 1080]
      }.freeze

      # The standard shape a width and height have, within 2%, or nil.
      def shape_key(width, height)
        return nil unless width.to_f.positive? && height.to_f.positive?

        ratio = width.to_f / height
        SIZE_SHAPES.find { |_key, (w, h)| ((ratio / (w.to_f / h)) - 1).abs < 0.02 }&.first
      end

      # Stored sizes: standard shapes only, each once, none the main design's own
      # shape, each with at least one layer. A layer bound to the feed takes the
      # field its main-design counterpart has, so every size fills the same way.
      def normalize_sizes(raw, main_canvas, main_layers)
        seen = [shape_key(main_canvas["width"], main_canvas["height"])].compact
        fields_by_id = main_layers.to_h { |layer| [layer["id"], layer["field"]] }

        Array(raw).grep(Hash).filter_map do |size|
          canvas = normalize_canvas(size["canvas"])
          key = shape_key(canvas["width"], canvas["height"])
          next if key.nil? || seen.include?(key)

          ids = []
          layers = Array(size["layers"]).first(MAX_LAYERS).filter_map { |layer| normalize_layer(layer, canvas, ids) }
          next if layers.empty?

          seen << key
          layers.each { |layer| layer["field"] ||= fields_by_id[layer["id"]] if layer["bind"] }
          give_bound_layers_fields(layers)
          { "key" => key, "canvas" => canvas, "layers" => layers }
        end
      end

      # A layer whose field is of the other kind (an image field on a text
      # layer) is shown as fixed design.
      def drop_mismatched_fields(layers, fields)
        kinds = fields.to_h { |field| [field["key"], field["kind"]] }
        layers.each do |layer|
          kind = kinds[layer["field"]] or next
          layer.delete("field") if (kind == "image") != (layer["type"] == "image")
        end
      end
    end
  end
end
