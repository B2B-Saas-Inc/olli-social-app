# frozen_string_literal: true

module Studio
  class ServerRender
    # src/lib/studio/fill.ts: what a layer shows for a set of values.
    module Fill
      module_function

      def hidden?(value)
        value.is_a?(Hash) && value["hidden"] == true
      end

      # A layer whose field a feed item left empty, with "hide" chosen.
      def layer_hidden?(layer, values)
        layer["type"] != "shape" && layer["field"].present? && hidden?(values[layer["field"]])
      end

      def text_for(layer, values)
        value = layer["field"] ? values[layer["field"]] : nil
        return "" if hidden?(value)

        value.is_a?(String) ? value : layer["text"].to_s
      end

      # An image key (see Pictures) or nil: the person's pick or the item's
      # picture, then the brand logo for a logo slot, then the template's own.
      def image_key(layer, values, theme)
        value = layer["field"] ? values[layer["field"]] : nil
        return nil if hidden?(value)

        picked = picked_key(value)
        return picked if picked
        return theme[:logo_asset_id] if layer["brand"] == "logo" && theme[:logo_asset_id]

        layer["asset_id"]
      end

      def picked_key(value)
        return nil unless value.is_a?(Hash)
        return value["asset_id"] if value["asset_id"].present?
        return "feed:#{value["feed_item_id"]}" if value["feed_item_id"].present?

        value["image_url"].present? ? "url:#{value["image_url"]}" : nil
      end

      def apply_transform(text, transform)
        case transform
        when "uppercase" then text.upcase
        when "lowercase" then text.downcase
        else text
        end
      end
    end
  end
end
