# frozen_string_literal: true

module Studio
  class ServerRender
    # src/lib/studio/sizes.ts: every size of a template, main first. A shape
    # with no stored layout is adapted from the main design.
    module Sizes
      SPAN = 0.9
      EDGE = 0.15
      MAIN_KEY = "main"
      SHAPES = TemplateSchema::Sizes::SIZE_SHAPES

      View = Struct.new(:key, :definition, keyword_init: true)

      module_function

      # Each is a View whose definition holds that size's canvas and layers.
      def of(definition)
        base = definition.except("sizes")
        own = main_key(definition)
        views = [View.new(key: own, definition: base)]
        SHAPES.each do |key, (width, height)|
          next if key == own

          layout = Array(definition["sizes"]).find { |size| size["key"] == key } ||
                   adapt(base, width: width, height: height)
          views << View.new(key: key, definition: base.merge("canvas" => layout["canvas"], "layers" => layout["layers"]))
        end
        views
      end

      def main_key(definition)
        canvas = definition["canvas"]
        TemplateSchema.shape_key(canvas["width"], canvas["height"]) || MAIN_KEY
      end

      # The main design laid out on another canvas.
      def adapt(main, width:, height:)
        from = main["canvas"]
        scale = [width.to_f / from["width"], height.to_f / from["height"]].min
        safe = SafeArea.adapt(from, width, height, scale)
        canvas = { "width" => width, "height" => height, "background" => from["background"] }
        canvas["safe_area"] = safe if safe
        from_box = SafeArea.content_box(from["width"], from["height"], from["safe_area"])
        to_box = SafeArea.content_box(width, height, safe)
        layers = main["layers"].map { |layer| adapt_layer(layer, from, canvas, [from_box, to_box], scale) }
        { "canvas" => canvas, "layers" => layers }
      end

      def adapt_layer(layer, from, to, boxes, scale)
        from_box, to_box = boxes
        x, w = axis(layer["x"], layer["width"], [from["width"], to["width"]], [from_box["x"], from_box["width"], to_box["x"], to_box["width"]], scale)
        y, h = axis(layer["y"], layer["height"], [from["height"], to["height"]], [from_box["y"], from_box["height"], to_box["y"], to_box["height"]],
                    scale)
        box = { "x" => round(x), "y" => round(y), "width" => [1, round(w)].max, "height" => [1, round(h)].max }
        layer.merge(box).merge(scaled_style(layer, scale))
      end

      def scaled_style(layer, scale)
        case layer["type"]
        when "text"
          style = layer["style"]
          size = round(style["size"] * scale, 1)
          { "style" => style.merge("size" => size, "min_size" => [size, round(style["min_size"] * scale, 1)].min,
                                   "letter_spacing" => round(style["letter_spacing"].to_f * scale, 1)) }
        when "image" then { "radius" => round(layer["radius"].to_f * scale) }
        else
          shape = { "radius" => round(layer["radius"].to_f * scale) }
          shape["stroke"] = layer["stroke"].merge("width" => [1, round(layer["stroke"]["width"] * scale)].max) if layer["stroke"]
          shape
        end
      end

      # One axis of a layer: its new start and length. +lengths+ are the
      # canvas lengths before and after; +box+ the content areas' [start,
      # length] before and after.
      def axis(start, length, lengths, box, scale)
        from_length, to_length = lengths
        from_start, from_span, to_start, to_span = box
        return [start * (to_length / from_length.to_f), length * (to_length / from_length.to_f)] if length >= from_length * SPAN

        if length >= from_span * SPAN
          k = to_span.to_f / from_span
          return [to_start + ((start - from_start) * k), length * k]
        end

        finish = start + length
        new_length = length * scale
        pos = place(start, finish, lengths, box, scale, new_length)
        inside = start >= 0 && finish <= from_length
        [inside && new_length <= to_length ? pos.clamp(0, to_length - new_length) : pos, new_length]
      end

      def place(start, finish, lengths, box, scale, new_length)
        from_length, to_length = lengths
        from_start, from_span, to_start, to_span = box
        touches_start = start <= 0
        touches_end = finish >= from_length
        near_start = start - from_start <= from_length * EDGE
        near_end = from_start + from_span - finish <= from_length * EDGE
        if touches_start && !touches_end then start * scale
        elsif touches_end && !touches_start then to_length - ((from_length - finish) * scale) - new_length
        elsif near_start && !near_end then to_start + ((start - from_start) * scale)
        elsif near_end && !near_start then to_start + to_span - ((from_start + from_span - finish) * scale) - new_length
        else to_start + (((start + (length_of(start, finish) / 2.0) - from_start) / from_span) * to_span) - (new_length / 2)
        end
      end

      def length_of(start, finish) = finish - start

      # JavaScript's Math.round (halves go up), to +places+ decimals.
      def round(value, places = 0)
        factor = 10**places
        result = ((value * factor) + 0.5).floor.to_f / factor
        places.zero? ? result.to_i : result
      end
    end
  end
end
