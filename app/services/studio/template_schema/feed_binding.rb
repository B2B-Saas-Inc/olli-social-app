# frozen_string_literal: true

module Studio
  module TemplateSchema
    # What lets a template take an RSS item: a layer's {{token}} binding and
    # what to do when it is empty, the canvas's safe area, and a field for
    # every bound layer. docs/studio-feed-fields.md describes the behaviour.
    module FeedBinding
      # How a text or image layer takes words or a picture from an RSS item, and
      # whether it keeps inside the canvas's safe area.
      def binding_keys(raw)
        bind = raw["type"] == "image" ? image_bind(raw["bind"]) : text_bind(raw["bind"])
        {
          "bind" => bind,
          "if_empty" => (pick(raw["if_empty"], IF_EMPTY) if bind),
          "ignore_safe_area" => (true if raw["ignore_safe_area"] == true)
        }
      end

      # Insets from each edge, in canvas pixels, that text and pictures stay
      # inside. Each side stays under half the canvas so some room is left.
      def normalize_safe_area(raw, width, height)
        return nil unless raw.is_a?(Hash)

        area = {
          "top" => num(raw["top"], 0, 0, (height / 2) - 1), "right" => num(raw["right"], 0, 0, (width / 2) - 1),
          "bottom" => num(raw["bottom"], 0, 0, (height / 2) - 1), "left" => num(raw["left"], 0, 0, (width / 2) - 1)
        }
        area.values.all?(&:zero?) ? nil : area
      end

      # A layer bound to the feed is always filled in through a field, so the
      # item's words land in the form and can still be changed before export.
      def give_bound_layers_fields(layers)
        keys = layers.filter_map { |l| l["field"] }.to_set
        layers.each do |layer|
          next unless layer["bind"] && layer["field"].nil?

          base = layer_field_key(layer["id"]) || layer["type"]
          key = base
          n = 1
          key = "#{base}_#{n += 1}" while keys.include?(key)
          keys << key
          layer["field"] = key
        end
      end
    end
  end
end
