# frozen_string_literal: true

module Studio
  class ServerRender
    # The canvas's safe area when a design is laid out on another shape, from
    # src/lib/studio/sizes.ts.
    module SafeArea
      module_function

      def adapt(from, width, height, scale)
        area = from["safe_area"] || {}
        scaled = %w[top right bottom left].index_with { |side| Sizes.round(area[side].to_f * scale) }
        if TemplateSchema.shape_key(width, height) == "9:16"
          scaled["top"] = [scaled["top"], (height * 0.14).round].max
          scaled["bottom"] = [scaled["bottom"], (height * 0.2).round].max
        end
        limits = { "top" => height, "bottom" => height, "left" => width, "right" => width }
        scaled.each_key { |side| scaled[side] = [scaled[side], (limits[side] / 2) - 1].min }
        scaled.values.all?(&:zero?) ? nil : scaled
      end

      def content_box(width, height, area)
        area ||= {}
        left = area["left"].to_f
        top = area["top"].to_f
        { "x" => left, "y" => top, "width" => width - left - area["right"].to_f, "height" => height - top - area["bottom"].to_f }
      end
    end
  end
end
