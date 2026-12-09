# frozen_string_literal: true

module Studio
  module TemplateSchema
    # How one layer and the fields that show layers are cleaned.
    module Layers
      def normalize_layer(raw, canvas, ids)
        return nil unless raw.is_a?(Hash) && LAYER_TYPES.include?(raw["type"])

        layer = {
          "id" => unique_id(raw["id"], raw["type"], ids),
          "type" => raw["type"],
          "name" => raw["name"].to_s.strip.slice(0, 60).presence,
          "x" => num(raw["x"], 0, -canvas["width"], canvas["width"] * 2),
          "y" => num(raw["y"], 0, -canvas["height"], canvas["height"] * 2),
          "width" => num(raw["width"], 100, 1, canvas["width"] * 2),
          "height" => num(raw["height"], 100, 1, canvas["height"] * 2),
          "rotation" => num(raw["rotation"], 0, -360, 360),
          "opacity" => num(raw["opacity"], 1, 0, 1),
          "field" => layer_field_key(raw["field"])
        }
        layer.merge!(binding_keys(raw)) unless raw["type"] == "shape"

        case raw["type"]
        when "text" then text_layer(layer, raw)
        when "image" then image_layer(layer, raw)
        when "shape" then shape_layer(layer, raw)
        end.compact
      end

      def text_layer(layer, raw)
        style = raw["style"].is_a?(Hash) ? raw["style"] : {}
        size = num(style["size"], 48, 6, 400)
        layer.merge(
          "text" => raw["text"].to_s.slice(0, MAX_TEXT),
          "style" => {
            "font" => font_ref(style["font"]),
            "size" => size,
            "min_size" => num(style["min_size"], [size / 2, 12].max, 6, size),
            "weight" => int(style["weight"], 400, 100, 900).round(-2).clamp(100, 900),
            "italic" => style["italic"] == true,
            "color" => color(style["color"], "palette.text"),
            "align" => pick(style["align"], ALIGNS),
            "vertical_align" => pick(style["vertical_align"], VERTICAL_ALIGNS),
            "line_height" => num(style["line_height"], 1.2, 0.7, 3),
            "letter_spacing" => num(style["letter_spacing"], 0, -20, 50),
            "transform" => pick(style["transform"], TRANSFORMS),
            "max_lines" => int(style["max_lines"], 0, 0, 20),
            "background" => color(style["background"], nil)
          }.compact
        )
      end

      def image_layer(layer, raw)
        asset_id = raw["asset_id"].to_s
        focus = raw["focus"].is_a?(Hash) ? raw["focus"] : nil
        layer.merge(
          "focus" => focus && { "x" => num(focus["x"], 0.5, 0, 1), "y" => num(focus["y"], 0.5, 0, 1) },
          "fit" => pick(raw["fit"], FITS),
          "radius" => num(raw["radius"], 0, 0, 2000),
          "asset_id" => (asset_id if asset_id.match?(UUID)),
          "brand" => ("logo" if raw["brand"] == "logo"),
          "placeholder" => raw["placeholder"].to_s.strip.slice(0, 80).presence
        )
      end

      def shape_layer(layer, raw)
        stroke = raw["stroke"].is_a?(Hash) ? raw["stroke"] : nil
        stroke_color = stroke && color(stroke["color"], nil)
        layer.except("field").merge(
          "shape" => pick(raw["shape"], SHAPES),
          "fill" => color(raw["fill"], nil),
          "radius" => num(raw["radius"], 0, 0, 2000),
          "stroke" => stroke_color && { "color" => stroke_color, "width" => num(stroke["width"], 2, 0, 100) }
        )
      end

      # Fields the AI or the editor listed, kept only when something shows them,
      # plus a field for every bound layer that has none.
      def normalize_fields(raw, layers, caption)
        listed = Array(raw).grep(Hash).index_by { |f| field_key(f["key"]) }.except(nil)
        bound = layers.filter_map { |l| l["field"] && [l["field"], l] }.uniq(&:first)
        bound << ["caption", nil] if caption

        fields = bound.first(MAX_FIELDS).map do |key, layer|
          build_field(key, listed[key] || {}, layer)
        end
        # A layer whose field was cut by the cap is shown as fixed design.
        kept = fields.to_set { |f| f["key"] }
        layers.each { |l| l.delete("field") if l["field"] && kept.exclude?(l["field"]) }
        fields
      end

      def build_field(key, raw, layer)
        kind = if layer.nil? then "long_text"
               elsif layer["type"] == "image" then "image"
               elsif FIELD_KINDS.include?(raw["kind"]) && raw["kind"] != "image" then raw["kind"]
               else "text"
               end
        field = {
          "key" => key,
          "label" => raw["label"].to_s.strip.slice(0, 60).presence || key.tr("_-", "  ").capitalize,
          "kind" => kind,
          "hint" => raw["hint"].to_s.strip.slice(0, 160).presence
        }
        unless kind == "image"
          limit = layer.nil? ? MAX_TEXT : [layer["text"].to_s.length * 2, 40].max
          field["max_chars"] = int(raw["max_chars"], limit, 1, MAX_TEXT)
        end
        field.compact
      end
    end
  end
end
